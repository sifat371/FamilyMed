from datetime import timedelta
from decimal import Decimal
from uuid import UUID

from sqlalchemy import select

from app.doses.models import ScheduledDose
from app.medications.models import MemberMedication
from app.medications.stock import running_low, stock_of
from tests.care_helpers import add_person, add_routine, dhaka, join, sign_up


async def _counted(client, db_session, quantity, *times):
    """A medicine whose first doses are tomorrow, counted today."""
    rafi = await sign_up(client, "Rafi")
    mother = await add_person(rafi)
    medicine, day = await add_routine(rafi, mother["id"], *times)
    path = f"/member-medications/{medicine['id']}/stock"
    saved = await rafi.call("PUT", path, quantity=quantity, unit="tablet")
    assert Decimal(saved["stock"]["left"]) == Decimal(quantity)
    medication = await db_session.get(MemberMedication, UUID(medicine["id"]))
    return rafi, mother, medication, day


async def _doses(db_session, medication):
    rows = await db_session.scalars(
        select(ScheduledDose)
        .where(ScheduledDose.member_medication_id == medication.id)
        .order_by(ScheduledDose.scheduled_at)
    )
    return list(rows)


async def _left(db_session, medication, now):
    return (await stock_of(db_session, [medication], now_utc=now))[medication.id]


async def test_taken_and_unmarked_doses_are_used_and_skipped_ones_are_not(client, db_session):
    _, _, medication, day = await _counted(client, db_session, "10", "08:00", "14:00", "20:00")
    taken, skipped, _ = (await _doses(db_session, medication))[:3]
    taken.status, taken.taken_at = "taken", taken.scheduled_at
    skipped.status, skipped.skipped_at = "skipped", skipped.scheduled_at
    await db_session.flush()

    assert (await _left(db_session, medication, dhaka(day, 15))).left == 9
    # The evening one was never marked.
    stock = await _left(db_session, medication, dhaka(day, 23))
    assert stock.left == 8
    # Three a day: 3 + 3 + 2, so the third day after is one short.
    assert stock.runs_out_on == day + timedelta(days=3)


async def test_an_answer_given_later_and_a_correction_change_what_is_left(client, db_session):
    _, _, medication, day = await _counted(client, db_session, "10", "08:00")
    dose = (await _doses(db_session, medication))[0]
    now = dhaka(day, 9)
    medication.stock_counted_at = now
    dose.status, dose.taken_at = "taken", dhaka(day, 8)
    await db_session.flush()
    # Marked after the count as taken before it: it was not in the box any more.
    assert (await _left(db_session, medication, now)).left == 10
    # Really taken after the count.
    dose.taken_at = dhaka(day, 9, 30)
    await db_session.flush()
    assert (await _left(db_session, medication, dhaka(day, 10))).left == 9
    dose.status = "skipped"
    await db_session.flush()
    assert (await _left(db_session, medication, dhaka(day, 10))).left == 10


async def test_a_dose_taken_early_counts_once(client, db_session):
    _, _, medication, day = await _counted(client, db_session, "10", "20:00")
    dose = (await _doses(db_session, medication))[0]
    dose.status, dose.taken_at = "taken", dhaka(day, 12)
    await db_session.flush()
    assert (await _left(db_session, medication, dhaka(day, 13))).left == 9
    assert (await _left(db_session, medication, dhaka(day, 21))).left == 9
    # Taken early, then the box was counted: it is already missing from the box.
    medication.stock_counted_at = dhaka(day, 13)
    await db_session.flush()
    assert (await _left(db_session, medication, dhaka(day, 21))).left == 10


async def test_a_count_that_cannot_be_right_asks_for_a_new_one(client, db_session):
    _, _, medication, day = await _counted(client, db_session, "1", "08:00", "20:00")
    first, second = (await _doses(db_session, medication))[:2]
    # Nobody marked anything: nothing is left, and never less than nothing.
    assert (await _left(db_session, medication, dhaka(day, 21))).left == 0
    for dose in (first, second):
        dose.status, dose.taken_at = "taken", dose.scheduled_at
    await db_session.flush()
    stock = await _left(db_session, medication, dhaka(day, 21))
    assert (stock.left, stock.runs_out_on) == (None, None)

    medication.stock_quantity = Decimal(30)
    second.unit = "capsule"
    await db_session.flush()
    assert (await _left(db_session, medication, dhaka(day, 21))).left is None


async def test_enough_for_a_short_course_never_runs_out(client, db_session):
    _, _, medication, day = await _counted(client, db_session, "3", "08:00")
    for dose in (await _doses(db_session, medication))[3:]:
        await db_session.delete(dose)  # as if the routine ended after three days
    await db_session.flush()
    assert (await _left(db_session, medication, dhaka(day, 7))).runs_out_on is None


async def test_buy_soon_begins_five_days_before(client, db_session):
    rafi, _, medication, day = await _counted(client, db_session, "10", "08:00")
    runs_out = day + timedelta(days=10)
    early = dhaka(runs_out - timedelta(days=6), 12)
    assert await running_low(db_session, rafi.id, now_utc=early) == []
    (low,) = await running_low(
        db_session, rafi.id, now_utc=dhaka(runs_out - timedelta(days=5), 12)
    )
    assert (low.medication_id, low.stock.runs_out_on) == (medication.id, runs_out)
    medication.status = "paused"
    await db_session.flush()
    late = dhaka(runs_out - timedelta(days=1), 12)
    assert await running_low(db_session, rafi.id, now_utc=late) == []


async def test_who_may_see_and_change_the_count(client, db_session):
    rafi, mother, medication, _ = await _counted(client, db_session, "1", "08:00")
    path = f"/member-medications/{medication.id}/stock"
    await db_session.commit()
    viewer, amma, stranger = [await sign_up(client, n) for n in ("Mitu", "Amma", "Else")]
    await join(rafi, viewer, "viewer")
    await join(rafi, amma, "self", mother["id"])

    assert len(await viewer.call("GET", "/running-low")) == 1
    assert len(await amma.call("GET", "/running-low")) == 1
    assert await stranger.call("GET", "/running-low") == []
    for other in (viewer, stranger):
        body = {"quantity": "5", "unit": "tablet"}
        await other.refused("PUT", path, 404, "MEDICATION_NOT_FOUND", **body)
        await other.refused("DELETE", path, 404, "MEDICATION_NOT_FOUND")
    await amma.call("PUT", path, quantity="40", unit="tablet")
    assert await rafi.call("GET", "/running-low") == []

    (listed,) = await rafi.call("GET", f"/family-members/{mother['id']}/medications")
    assert Decimal(listed["stock"]["left"]) == 40
    assert (await rafi.call("DELETE", path))["stock"] is None


async def test_impossible_counts_are_refused(client, db_session):
    rafi, _, medication, _ = await _counted(client, db_session, "1", "08:00")
    path = f"/member-medications/{medication.id}/stock"
    for quantity, unit in (("-1", "tablet"), ("10001", "tablet"), ("NaN", "tablet"), ("5", " ")):
        await rafi.call("PUT", path, 422, quantity=quantity, unit=unit)
