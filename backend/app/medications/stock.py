"""How much of a medicine is left, worked out from the last count and the doses since.

It is an estimate and must read like one. A dose nobody marked may well have been taken, so
it counts as used: hearing "buy soon" a day early is harmless, a day late is not.
"""

from datetime import UTC, date, datetime, timedelta
from decimal import Decimal
from uuid import UUID
from zoneinfo import ZoneInfo

from sqlalchemy import or_, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.doses.models import ScheduledDose
from app.families.access import member_access
from app.families.models import FamilyMember
from app.medications.models import MemberMedication
from app.medications.repository import require_accessible_medication
from app.medications.schemas import RunningLowItem, StockResponse

# Enough for a weekend and a pharmacy that has to order it.
BUY_SOON = timedelta(days=5)


async def count_stock(
    session: AsyncSession,
    user_id: UUID,
    medication_id: UUID,
    quantity: Decimal,
    unit: str,
    *,
    now_utc: datetime | None = None,
) -> MemberMedication:
    medication = await require_accessible_medication(
        session, user_id, medication_id, for_write=True
    )
    medication.stock_quantity = quantity
    medication.stock_unit = unit
    medication.stock_counted_at = now_utc or datetime.now(UTC)
    await session.commit()
    await session.refresh(medication)
    return medication


async def forget_stock(
    session: AsyncSession, user_id: UUID, medication_id: UUID
) -> MemberMedication:
    medication = await require_accessible_medication(
        session, user_id, medication_id, for_write=True
    )
    medication.stock_quantity = medication.stock_unit = medication.stock_counted_at = None
    await session.commit()
    await session.refresh(medication)
    return medication


async def stock_of(
    session: AsyncSession,
    medications: list[MemberMedication],
    *,
    now_utc: datetime | None = None,
) -> dict[UUID, StockResponse]:
    """Only for medicines that were counted."""
    now_utc = now_utc or datetime.now(UTC)
    counted = {item.id: item for item in medications if item.stock_counted_at is not None}
    if not counted:
        return {}
    rows = await session.execute(
        select(
            ScheduledDose.member_medication_id,
            ScheduledDose.status,
            ScheduledDose.scheduled_at,
            ScheduledDose.taken_at,
            ScheduledDose.scheduled_local_date,
            ScheduledDose.timezone,
            ScheduledDose.quantity,
            ScheduledDose.unit,
        )
        .join(MemberMedication, MemberMedication.id == ScheduledDose.member_medication_id)
        .where(
            ScheduledDose.member_medication_id.in_(counted),
            ScheduledDose.status != "skipped",
            or_(
                ScheduledDose.scheduled_at > MemberMedication.stock_counted_at,
                ScheduledDose.taken_at > MemberMedication.stock_counted_at,
            ),
        )
        .order_by(ScheduledDose.scheduled_at)
    )
    doses: dict[UUID, list] = {medication_id: [] for medication_id in counted}
    for row in rows:
        doses[row.member_medication_id].append(row)
    return {
        medication_id: _estimate(item, doses[medication_id], now_utc)
        for medication_id, item in counted.items()
    }


def _estimate(medication: MemberMedication, doses: list, now_utc: datetime) -> StockResponse:
    taken = unmarked = Decimal(0)
    ahead: list = []
    same_unit = True
    for dose in doses:
        if dose.status == "taken":
            # Taken before the count, or marked later as taken before it: already counted.
            if dose.taken_at <= medication.stock_counted_at:
                continue
            taken += dose.quantity
        elif dose.scheduled_at > now_utc:
            ahead.append(dose)
        elif dose.scheduled_at > medication.stock_counted_at:
            unmarked += dose.quantity
        else:
            continue
        same_unit = same_unit and _unit(dose.unit) == _unit(medication.stock_unit)

    left: Decimal | None = None
    runs_out_on: date | None = None
    buy_soon = False
    # More was taken than there was, or it is measured differently now.
    if same_unit and taken <= medication.stock_quantity:
        left = max(Decimal(0), medication.stock_quantity - taken - unmarked)
        remaining = left
        for dose in ahead:
            remaining -= dose.quantity
            if remaining < 0:
                runs_out_on = dose.scheduled_local_date
                today = now_utc.astimezone(ZoneInfo(dose.timezone)).date()
                buy_soon = runs_out_on <= today + BUY_SOON
                break
    return StockResponse(
        unit=medication.stock_unit,
        counted_at=medication.stock_counted_at,
        left=left,
        runs_out_on=runs_out_on,
        buy_soon=buy_soon,
    )


def _unit(value: str) -> str:
    return value.strip().lower()


async def running_low(
    session: AsyncSession, user_id: UUID, *, now_utc: datetime | None = None
) -> list[RunningLowItem]:
    """What to buy in the coming days, the most urgent first."""
    medications = list(
        await session.scalars(
            select(MemberMedication)
            .join(FamilyMember, FamilyMember.id == MemberMedication.family_member_id)
            .where(
                member_access(user_id),
                MemberMedication.status == "active",
                MemberMedication.stock_counted_at.is_not(None),
            )
            .order_by(MemberMedication.display_name, MemberMedication.id)
        )
    )
    stock = await stock_of(session, medications, now_utc=now_utc)
    low = [
        RunningLowItem(
            medication_id=item.id,
            family_member_id=item.family_member_id,
            display_name=item.display_name,
            strength=item.strength,
            stock=stock[item.id],
        )
        for item in medications
        if stock[item.id].buy_soon
    ]
    return sorted(low, key=lambda item: item.stock.runs_out_on)
