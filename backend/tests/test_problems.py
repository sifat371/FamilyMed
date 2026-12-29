from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import select

from app.care.worker import forget_old_problems
from app.problems import router
from app.problems.models import ProblemReport

FRAME = "_TodayState.build.<anonymous closure> (package:familymed/features/today/today.dart:12:3)"
REPORT = {"app_version": "1.0.0+2", "kind": "StateError", "stack": [FRAME], "times": 2}


async def _saved(db_session):
    return list(
        await db_session.scalars(select(ProblemReport).execution_options(populate_existing=True))
    )


async def test_the_same_failure_is_counted_not_repeated(client, db_session):
    for _ in range(2):
        assert (await client.post("/api/v1/problems", json=REPORT)).status_code == 204
    other = {**REPORT, "app_version": "1.0.1"}
    assert (await client.post("/api/v1/problems", json=other)).status_code == 204
    saved = {row.app_version: row for row in await _saved(db_session)}
    assert saved["1.0.0+2"].times == 4
    assert saved["1.0.0+2"].stack == FRAME
    assert saved["1.0.1"].times == 2


@pytest.mark.parametrize(
    "change",
    [
        {"message": "Napa 500 mg could not be saved"},
        {"user_id": "someone"},
        {"kind": "Bad state: Napa 500 mg!"},
        {"stack": ["Amma takes Napa 500 mg at 8"]},
        {"stack": ["\u001b[31mred (package:a/b.dart:1:2)"]},
        {"stack": ["আম্মা (package:a/b.dart:1:2)"]},
        {"stack": [FRAME] * 31},
        {"times": 0},
        {"app_version": "x" * 21},
    ],
)
async def test_anything_but_places_in_the_program_is_refused(client, db_session, change):
    response = await client.post("/api/v1/problems", json={**REPORT, **change})
    assert response.status_code == 422
    assert await _saved(db_session) == []


async def test_old_ones_go_and_the_table_stays_small(client, db_session, monkeypatch):
    long_ago = datetime.now(UTC) - timedelta(days=91)
    db_session.add(
        ProblemReport(
            fingerprint="old", app_version="1", kind="X", stack="", times=1,
            first_seen=long_ago, last_seen=long_ago,
        )
    )
    await db_session.flush()
    await forget_old_problems(db_session, datetime.now(UTC))
    monkeypatch.setattr(router, "MOST_KINDS", 1)
    assert (await client.post("/api/v1/problems", json=REPORT)).status_code == 204
    another = {**REPORT, "kind": "TypeError"}
    assert (await client.post("/api/v1/problems", json=another)).status_code == 204
    assert (await client.post("/api/v1/problems", json=REPORT)).status_code == 204
    assert [(row.kind, row.times) for row in await _saved(db_session)] == [("StateError", 4)]
