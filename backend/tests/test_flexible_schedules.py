"""Weekday and every-N-days routines, and the bounded daily refresh."""

from datetime import UTC, date, datetime, timedelta

import pytest
from sqlalchemy import event, select
from test_schedules import _headers, _schedule_payload, _setup_medication, _uuid

from app.db import engine
from app.doses.models import DoseLog, ScheduledDose
from app.doses.reconciliation import reconcile_schedule
from app.schedules.generation import (
    generate_schedule_window,
    mask_to_weekdays,
    occurs_on,
    weekdays_to_mask,
)
from app.schedules.models import MedicationSchedule


async def _create(client, email: str, **repeat):
    auth, _, medication = await _setup_medication(client, email)
    response = await client.post(
        f"/api/v1/member-medications/{medication['id']}/schedules",
        headers=_headers(auth),
        json={**_schedule_payload(), **repeat},
    )
    return auth, response


async def _dates(db_session, schedule_id) -> list[date]:
    return sorted(
        set(
            await db_session.scalars(
                select(ScheduledDose.scheduled_local_date).where(
                    ScheduledDose.schedule_id == _uuid(schedule_id)
                )
            )
        )
    )


def test_weekday_mask_round_trip():
    for days in ([1], [7], [1, 3, 5], [1, 2, 3, 4, 5, 6, 7]):
        assert mask_to_weekdays(weekdays_to_mask(days)) == days
    assert weekdays_to_mask(None) is None
    assert mask_to_weekdays(None) is None


def test_interval_is_counted_from_the_start_date():
    schedule = MedicationSchedule(
        repeat_kind="interval", interval_days=3, start_date=date(2026, 9, 23)
    )
    hits = [d for d in range(10) if occurs_on(schedule, date(2026, 9, 23) + timedelta(days=d))]
    assert hits == [0, 3, 6, 9]


async def test_routine_without_repeat_fields_stays_daily(client):
    _, response = await _create(client, "daily@example.com")
    assert response.status_code == 201
    body = response.json()
    assert (body["repeat_kind"], body["weekdays"], body["interval_days"]) == ("daily", None, None)


async def test_weekly_medicine_only_creates_doses_on_its_day(client, db_session):
    _, response = await _create(
        client, "weekly@example.com", repeat_kind="weekdays", weekdays=[5, 5]
    )
    assert response.status_code == 201
    body = response.json()
    assert body["weekdays"] == [5]
    dates = await _dates(db_session, body["id"])
    assert 4 <= len(dates) <= 5
    assert {d.isoweekday() for d in dates} == {5}


async def test_every_other_day_keeps_its_rhythm_across_windows(client, db_session):
    _, response = await _create(
        client,
        "alternate@example.com",
        repeat_kind="interval",
        interval_days=2,
    )
    assert response.status_code == 201
    schedule_id = _uuid(response.json()["id"])
    now = datetime.now(UTC)
    for later in (17, 31):
        await generate_schedule_window(db_session, schedule_id, now + timedelta(days=later))
    dates = await _dates(db_session, schedule_id)
    assert len(dates) > 25
    assert {(b - a).days for a, b in zip(dates, dates[1:], strict=False)} == {2}


@pytest.mark.parametrize(
    "repeat",
    [
        {"repeat_kind": "weekdays"},
        {"repeat_kind": "weekdays", "weekdays": []},
        {"repeat_kind": "weekdays", "weekdays": [0]},
        {"repeat_kind": "weekdays", "weekdays": [8]},
        {"repeat_kind": "weekdays", "weekdays": [1], "interval_days": 2},
        {"repeat_kind": "interval"},
        {"repeat_kind": "interval", "interval_days": 1},
        {"repeat_kind": "interval", "interval_days": 31},
        {"repeat_kind": "daily", "weekdays": [1]},
        {"weekdays": [1]},
        {"repeat_kind": "monthly"},
    ],
)
async def test_contradictory_repeats_are_rejected(client, repeat):
    _, response = await _create(client, "bad-repeat@example.com", **repeat)
    assert response.status_code == 422


async def test_editing_replaces_future_doses_with_the_new_rhythm(client, db_session):
    auth, created = await _create(client, "edit-repeat@example.com")
    schedule_id = created.json()["id"]
    response = await client.patch(
        f"/api/v1/schedules/{schedule_id}",
        headers=_headers(auth),
        json={**_schedule_payload(), "repeat_kind": "weekdays", "weekdays": [1, 4]},
    )
    assert response.status_code == 200
    assert response.json()["weekdays"] == [1, 4]
    future = [d for d in await _dates(db_session, schedule_id) if d > date.today()]
    assert {d.isoweekday() for d in future} == {1, 4}


async def test_an_older_app_cannot_turn_a_weekly_medicine_daily(client, db_session):
    auth, created = await _create(
        client, "older-app@example.com", repeat_kind="weekdays", weekdays=[5]
    )
    schedule_id = created.json()["id"]
    response = await client.patch(
        f"/api/v1/schedules/{schedule_id}",
        headers=_headers(auth),
        json=_schedule_payload(),
    )
    assert response.status_code == 409
    assert response.json()["error"]["code"] == "REPEAT_REQUIRED"
    assert {d.isoweekday() for d in await _dates(db_session, schedule_id)} == {5}


async def test_refresh_does_not_reload_finished_history(client, db_session):
    _, created = await _create(client, "long-history@example.com")
    schedule_id = _uuid(created.json()["id"])
    now = datetime.now(UTC)
    # Miss everything for 60 days, then refresh again.
    for offset in (0, 29, 58, 60):
        at = now + timedelta(days=offset)
        await generate_schedule_window(db_session, schedule_id, at)
        await reconcile_schedule(db_session, schedule_id, at)
    missed = list(
        await db_session.scalars(
            select(ScheduledDose).where(
                ScheduledDose.schedule_id == schedule_id, ScheduledDose.status == "missed"
            )
        )
    )
    assert len(missed) > 100
    logs = list(
        await db_session.scalars(
            select(DoseLog.scheduled_dose_id).where(
                DoseLog.action == "missed",
                DoseLog.scheduled_dose_id.in_([dose.id for dose in missed]),
            )
        )
    )
    assert len(logs) == len(set(logs)) == len(missed)

    statements: list[str] = []

    def record(_conn, _cursor, statement, *_):
        statements.append(statement)

    event.listen(engine.sync_engine, "before_cursor_execute", record)
    try:
        await reconcile_schedule(db_session, schedule_id, now + timedelta(days=60, minutes=1))
    finally:
        event.remove(engine.sync_engine, "before_cursor_execute", record)
    assert len(statements) <= 4
