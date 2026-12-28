import asyncio
from datetime import UTC, datetime, timedelta

import pytest
from httpx import ASGITransport, AsyncClient
from sqlalchemy import func, select, update

from app.auth.account_deletion import delete_account
from app.care.alerts import raise_alerts
from app.care.models import DOSE_NOT_MARKED, CareEvent
from app.care.worker import refresh_schedules
from app.db import async_session_factory
from app.doses.models import DoseLog, ScheduledDose
from app.families.models import FamilyMember
from app.main import app
from app.schedules.models import MedicationSchedule
from app.users.models import User
from tests.care_helpers import add_person, add_routine, dhaka, join, sign_up


async def _late(account):
    return [
        event
        for event in await account.call("GET", "/care-events")
        if event["kind"] == DOSE_NOT_MARKED
    ]


async def _amma_and_rafi(client, *times):
    rafi, amma = await sign_up(client, "Rafi"), await sign_up(client, "Amma")
    mother = await add_person(rafi)
    await join(rafi, amma, "self", mother["id"])  # switches on an alert after 60 minutes
    medicine, day = await add_routine(rafi, mother["id"], *times)
    return rafi, amma, mother, medicine, day


async def test_one_alert_to_the_right_person_after_the_waiting_time(client, db_session):
    rafi, amma, mother, _, day = await _amma_and_rafi(client, "08:00", "20:00")
    assert await raise_alerts(db_session, dhaka(day, 8, 59)) == 0
    assert await raise_alerts(db_session, dhaka(day, 9)) == 1
    assert await raise_alerts(db_session, dhaka(day, 9, 1)) == 0
    assert await raise_alerts(db_session, dhaka(day, 12)) == 0

    (event,) = await _late(rafi)
    assert (event["family_member_name"], event["doses"][0]["medication_name"]) == ("Amma", "Napa")
    assert await _late(amma) == []

    await rafi.call("POST", "/care-events/received", 204, ids=[event["id"]])
    assert await _late(rafi) == []
    assert await raise_alerts(db_session, dhaka(day, 21)) == 1  # the evening is a new one


async def test_nobody_else_can_clear_an_alert(client, db_session):
    rafi, amma, _, _, day = await _amma_and_rafi(client, "08:00")
    await raise_alerts(db_session, dhaka(day, 9))
    (event,) = await _late(rafi)
    await amma.call("POST", "/care-events/received", 204, ids=[event["id"]])
    assert len(await _late(rafi)) == 1


async def test_medicines_at_the_same_time_are_one_alert(client, db_session):
    rafi, _, mother, _, day = await _amma_and_rafi(client, "08:00")
    await add_routine(rafi, mother["id"], "08:00", name="Seclo")
    assert await raise_alerts(db_session, dhaka(day, 9)) == 1
    (event,) = await _late(rafi)
    assert {dose["medication_name"] for dose in event["doses"]} == {"Napa", "Seclo"}


async def test_an_answered_dose_raises_nothing_and_a_late_answer_is_shown(client, db_session):
    rafi, amma, _, _, day = await _amma_and_rafi(client, "08:00", "20:00")
    morning, evening = (await amma.call("GET", "/reminder-doses"))[:2]

    async def take(dose, action):
        await amma.call(
            "POST",
            f"/doses/{dose['id']}/taken",
            client_action_id=f"7f0c3b0e-0000-4000-8000-00000000000{action}",
            occurred_at=datetime.now(UTC).isoformat(),
        )

    await take(morning, 1)
    assert await raise_alerts(db_session, dhaka(day, 9)) == 0
    assert await raise_alerts(db_session, dhaka(day, 21)) == 1
    await take(evening, 2)
    (event,) = await _late(rafi)
    assert event["doses"][0]["status"] == "taken"


async def test_a_snooze_moves_the_alert(client, db_session):
    _, _, _, _, day = await _amma_and_rafi(client, "08:00")
    await db_session.execute(
        update(ScheduledDose)
        .where(ScheduledDose.scheduled_local_date == day)
        .values(status="pending", snoozed_until=dhaka(day, 8, 30))
    )
    assert await raise_alerts(db_session, dhaka(day, 9, 29)) == 0
    assert await raise_alerts(db_session, dhaka(day, 9, 30)) == 1


@pytest.mark.parametrize("what", ["off", "stopped", "server was down", "switched on later"])
async def test_no_alert_when(client, db_session, what):
    rafi, _, mother, medicine, day = await _amma_and_rafi(client, "08:00")
    now = dhaka(day, 9)
    if what == "off":
        await rafi.call("PUT", f"/family-members/{mother['id']}/alert", after_minutes=None)
    elif what == "stopped":
        await db_session.execute(
            update(MedicationSchedule)
            .where(MedicationSchedule.member_medication_id == medicine["id"])
            .values(status="paused")
        )
    elif what == "server was down":
        now = dhaka(day, 21, 1)
    else:
        await db_session.execute(update(FamilyMember).values(alert_from=dhaka(day, 8, 1)))
    assert await raise_alerts(db_session, now) == 0


async def test_the_owner_hears_it_when_the_chosen_person_has_left(client, db_session):
    mitu = await sign_up(client, "Mitu")
    rafi, _, mother, _, day = await _amma_and_rafi(client, "08:00")
    family_id = await join(rafi, mitu, "viewer")
    await rafi.call(
        "PUT", f"/family-members/{mother['id']}/alert", user_id=str(mitu.id), after_minutes=60
    )
    await mitu.call("DELETE", f"/families/{family_id}/people/{mitu.id}", 204)
    assert await raise_alerts(db_session, dhaka(day, 9)) == 1
    assert len(await _late(rafi)) == 1


@pytest.fixture
async def real_client():
    """Really saves, so that several connections see the same family. Cleans up after."""
    async with AsyncClient(transport=ASGITransport(app=app), base_url="http://test") as client:
        yield client


async def _forget(*accounts):
    async with async_session_factory() as session:
        for account in accounts:
            user = await session.get(User, account.id)
            user.google_subject = f"test-{user.id}"
            await delete_account(session, user, google_subject=user.google_subject)


async def test_many_workers_and_phones_at_once_make_one_of_everything(real_client):
    rafi, amma, mother, _, day = await _amma_and_rafi(real_client, "08:00")
    try:
        async def alert():
            async with async_session_factory() as session:
                return await raise_alerts(session, dhaka(day, 9))

        raised = await asyncio.gather(*(alert() for _ in range(8)))
        assert sum(raised) == 1

        # Workers and both phones refresh two days later, all at the same moment.
        later = dhaka(day + timedelta(days=2), 7)
        await asyncio.gather(
            *(refresh_schedules(async_session_factory, later) for _ in range(4)),
            *(person.call("GET", "/today") for person in (rafi, amma) * 3),
        )
        async with async_session_factory() as session:
            mine = ScheduledDose.family_member_id == mother["id"]
            days = list(
                await session.scalars(select(ScheduledDose.scheduled_local_date).where(mine))
            )
            assert len(days) == len(set(days)) >= 30
            missed = await session.scalar(
                select(func.count())
                .select_from(DoseLog)
                .join(ScheduledDose, ScheduledDose.id == DoseLog.scheduled_dose_id)
                .where(mine, DoseLog.action == "missed")
            )
            assert missed == 2
            assert (
                await session.scalar(
                    select(func.count())
                    .select_from(CareEvent)
                    .where(
                        CareEvent.family_member_id == mother["id"],
                        CareEvent.kind == DOSE_NOT_MARKED,
                    )
                )
                == 1
            )
    finally:
        await _forget(amma, rafi)


async def test_two_phones_answering_at_once_leave_one_answer(real_client):
    rafi, amma, _, _, _ = await _amma_and_rafi(real_client, "08:00")
    try:
        dose = (await amma.call("GET", "/reminder-doses"))[0]
        now = datetime.now(UTC).isoformat()

        async def answer(person, action, number):
            response = await real_client.post(
                f"/api/v1/doses/{dose['id']}/{action}",
                headers=person._headers,
                json={
                    "client_action_id": f"7f0c3b0e-0000-4000-9000-00000000000{number}",
                    "occurred_at": now,
                },
            )
            return response.status_code

        codes = await asyncio.gather(answer(amma, "taken", 1), answer(rafi, "skip", 2))
        assert sorted(codes) == [200, 409]
    finally:
        await _forget(amma, rafi)
