"""Work that must happen while nobody has the app open.

It runs inside the server process, so there is no second service to host. Everything it
does is protected by row locks, so running it twice at once is harmless.
"""

import asyncio
import logging
from contextlib import suppress
from datetime import UTC, datetime, timedelta

from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.care.alerts import raise_alerts
from app.doses.reconciliation import reconcile_schedule
from app.prescriptions.cloud import CloudExtractor
from app.prescriptions.service import read_next_in_line
from app.problems.models import ProblemReport
from app.schedules.generation import generate_schedule_window
from app.schedules.models import MedicationSchedule

logger = logging.getLogger("familymed.worker")
TICK_SECONDS = 60
READ_CHECK_SECONDS = 2
REFRESH_EVERY = timedelta(hours=1)
# The privacy page promises this.
KEEP_PROBLEMS = timedelta(days=90)


async def refresh_schedules(factory: async_sessionmaker[AsyncSession], now_utc: datetime) -> None:
    """Creates coming doses and closes old ones for everybody, not only for families who
    open the app."""
    async with factory() as session:
        schedule_ids = list(
            await session.scalars(
                select(MedicationSchedule.id)
                .where(MedicationSchedule.status.in_(["active", "paused"]))
                .order_by(MedicationSchedule.id)
            )
        )
    for schedule_id in schedule_ids:
        # One transaction each: a problem with one routine must not stop the others.
        try:
            async with factory() as session:
                await generate_schedule_window(session, schedule_id, now_utc)
                await reconcile_schedule(session, schedule_id, now_utc)
                await session.commit()
        except Exception as error:
            # The kind of error only: its text could hold what a person takes.
            logger.error("A routine could not be refreshed: %s", type(error).__name__)


async def forget_old_problems(session: AsyncSession, now_utc: datetime) -> None:
    await session.execute(
        delete(ProblemReport).where(ProblemReport.last_seen < now_utc - KEEP_PROBLEMS)
    )
    await session.commit()


async def read_photos_forever(
    factory: async_sessionmaker[AsyncSession], extractor: CloudExtractor
) -> None:
    """One photo at a time: the reading model uses the whole processor."""
    while True:
        busy = False
        try:
            async with factory() as session:
                busy = await read_next_in_line(session, extractor, datetime.now(UTC))
        except Exception as error:
            logger.error("A photo could not be read: %s", type(error).__name__)
        if not busy:
            await asyncio.sleep(READ_CHECK_SECONDS)


async def run_forever(factory: async_sessionmaker[AsyncSession]) -> None:
    refreshed_at: datetime | None = None
    while True:
        now = datetime.now(UTC)
        try:
            if refreshed_at is None or now - refreshed_at >= REFRESH_EVERY:
                await refresh_schedules(factory, now)
                refreshed_at = now
                async with factory() as session:
                    await forget_old_problems(session, now)
            async with factory() as session:
                raised = await raise_alerts(session, now)
            if raised:
                logger.info("%d alerts saved.", raised)
        except Exception as error:
            logger.error("The worker round failed: %s", type(error).__name__)
        await asyncio.sleep(TICK_SECONDS)


async def stop(task: "asyncio.Task[None]") -> None:
    task.cancel()
    with suppress(asyncio.CancelledError):
        await task
