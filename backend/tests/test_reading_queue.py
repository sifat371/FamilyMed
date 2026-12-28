"""Several photos at once: each waits its turn, and none is lost."""

import asyncio
from datetime import UTC, datetime, timedelta
from uuid import UUID

import pytest
from sqlalchemy import update

from app.db import async_session_factory
from app.main import app
from app.prescriptions.cloud import (
    CloudExtractionError,
    ExtractedMedicine,
    ExtractedPrescription,
    get_cloud_extractor,
)
from app.prescriptions.models import Prescription
from app.prescriptions.service import read_next_in_line
from tests.care_helpers import add_person, forget, join, sign_up
from tests.test_prescriptions_api import FakeExtractor, upload

IN_LINE = {"engine": "cloud", "cloud_consent": True, "wait": False}


def _reader(name="Napa"):
    return FakeExtractor(
        ExtractedPrescription(
            medicines=[ExtractedMedicine(raw_text=f"Tab. {name} 1+0+1", read_name=name)]
        )
    )


@pytest.fixture(autouse=True)
def _own_server():
    app.dependency_overrides[get_cloud_extractor] = lambda: _reader()
    yield
    app.dependency_overrides.pop(get_cloud_extractor, None)


async def _photo(client, account, member_id):
    created = await upload(client, {"access_token": account.token}, member_id)
    assert created.status_code == 201, created.text
    return created.json()["id"]


async def _five_in_line(client):
    rafi = await sign_up(client, "Rafi")
    mother = await add_person(rafi)
    ids = [await _photo(client, rafi, mother["id"]) for _ in range(5)]
    for index, photo in enumerate(ids):
        answer = await rafi.call("POST", f"/prescriptions/{photo}/extract", **IN_LINE)
        assert (answer["status"], answer["ahead"]) == ("queued", index)
    return rafi, mother, ids


async def test_five_photos_at_once_all_finish_in_order(client, db_session):
    rafi, _, ids = await _five_in_line(client)
    reader = _reader()
    for done, photo in enumerate(ids, start=1):
        assert await read_next_in_line(db_session, reader, datetime.now(UTC))
        detail = await rafi.call("GET", f"/prescriptions/{photo}")
        assert (detail["status"], detail["ahead"]) == ("needs_review", None)
        assert [item["read_name"] for item in detail["extractions"]] == ["Napa"]
        waiting = await rafi.call("GET", "/prescriptions/waiting")
        assert sum(item["status"] == "queued" for item in waiting) == 5 - done
    assert not await read_next_in_line(db_session, reader, datetime.now(UTC))
    assert reader.calls == 5


async def test_asking_twice_keeps_the_place_in_line(client, db_session):
    rafi, _, ids = await _five_in_line(client)
    again = await rafi.call("POST", f"/prescriptions/{ids[0]}/extract", **IN_LINE)
    assert (again["status"], again["ahead"]) == ("queued", 0)


async def test_a_photo_that_cannot_be_read_does_not_hold_up_the_line(client, db_session):
    rafi, _, ids = await _five_in_line(client)
    broken = FakeExtractor(error=CloudExtractionError("invalid_output"))
    assert await read_next_in_line(db_session, broken, datetime.now(UTC))
    assert (await rafi.call("GET", f"/prescriptions/{ids[0]}"))["status"] == "failed"
    assert await read_next_in_line(db_session, _reader(), datetime.now(UTC))
    assert (await rafi.call("GET", f"/prescriptions/{ids[1]}"))["status"] == "needs_review"


async def test_the_phone_can_read_it_while_it_waits(client, db_session):
    rafi, _, ids = await _five_in_line(client)
    body = {"engine": "on_device", "ocr_text": "Tab. Seclo 20 mg\n1+0+1"}
    read = await rafi.call("POST", f"/prescriptions/{ids[0]}/extract", **body)
    assert read["status"] == "needs_review"
    reader = _reader()
    while await read_next_in_line(db_session, reader, datetime.now(UTC)):
        pass
    assert reader.calls == 4


async def test_a_server_that_stopped_while_reading_says_failed(client, db_session):
    rafi, _, ids = await _five_in_line(client)
    long_ago = datetime.now(UTC) - timedelta(minutes=11)
    await db_session.execute(
        update(Prescription)
        .where(Prescription.id == UUID(ids[0]))
        .values(status="processing", processing_started_at=long_ago)
    )
    await db_session.commit()
    await read_next_in_line(db_session, _reader(), datetime.now(UTC))
    assert (await rafi.call("GET", f"/prescriptions/{ids[0]}"))["status"] == "failed"


async def test_only_those_who_may_change_records_see_what_waits(client):
    mitu, stranger = await sign_up(client, "Mitu"), await sign_up(client, "Stranger")
    rafi, _, _ = await _five_in_line(client)
    await join(rafi, mitu, "viewer")
    assert await mitu.call("GET", "/prescriptions/waiting") == []
    assert await stranger.call("GET", "/prescriptions/waiting") == []


async def test_older_apps_still_get_the_result_in_the_answer(client):
    rafi = await sign_up(client, "Rafi")
    photo = await _photo(client, rafi, (await add_person(rafi))["id"])
    detail = await rafi.call(
        "POST", f"/prescriptions/{photo}/extract", engine="cloud", cloud_consent=True
    )
    assert detail["status"] == "needs_review"


async def test_two_readers_never_take_the_same_photo(real_client):
    rafi, _, _ = await _five_in_line(real_client)
    reader = _reader()

    async def work():
        async with async_session_factory() as session:
            while await read_next_in_line(session, reader, datetime.now(UTC)):
                pass

    try:
        await asyncio.gather(work(), work(), work())
        assert reader.calls == 5
    finally:
        await forget(rafi)
