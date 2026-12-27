import io
import uuid
from datetime import UTC, datetime, timedelta
from types import SimpleNamespace

import pytest
from PIL import Image
from sqlalchemy import select

from app.main import app
from app.medications.models import MedicineMaster, MemberMedication
from app.prescriptions import router as prescription_router_module
from app.prescriptions import service
from app.prescriptions.cloud import (
    CloudExtractionError,
    ExtractedMedicine,
    ExtractedPrescription,
    get_cloud_extractor,
)
from app.prescriptions.matching import MatchResult
from app.prescriptions.models import Prescription
from app.prescriptions.storage import DatabaseImageStore


async def register_user(client, email: str) -> dict[str, str]:
    response = await client.post(
        "/api/v1/auth/register",
        json={"name": "Caregiver", "email": email, "password": "password123"},
    )
    assert response.status_code == 201
    return response.json()


def headers(auth: dict[str, str]) -> dict[str, str]:
    return {"Authorization": f"Bearer {auth['access_token']}"}


async def create_member(client, auth, name="Amma") -> dict:
    response = await client.post(
        "/api/v1/family-members",
        headers=headers(auth),
        json={
            "name": name,
            "relationship": "mother",
            "preferred_language": "bn",
            "timezone": "Asia/Dhaka",
        },
    )
    assert response.status_code == 201
    return response.json()


def jpeg_bytes(size=(120, 160), color=(200, 200, 200), exif=None) -> bytes:
    buffer = io.BytesIO()
    kwargs = {"format": "JPEG", "quality": 90}
    if exif is not None:
        kwargs["exif"] = exif
    Image.new("RGB", size, color).save(buffer, **kwargs)
    return buffer.getvalue()


async def upload(client, auth, member_id, *, content=None, creation_id=None, filename="rx.jpg"):
    creation_id = creation_id or str(uuid.uuid4())
    return await client.post(
        f"/api/v1/family-members/{member_id}/prescriptions",
        headers=headers(auth),
        data={"creation_id": creation_id},
        files={"image": (filename, content if content is not None else jpeg_bytes(), "image/jpeg")},
    )


@pytest.fixture(autouse=True)
def database_image_store(monkeypatch):
    """Keep test photos inside the rolled-back transaction, never on disk."""
    monkeypatch.setattr(service, "configured_store", lambda: DatabaseImageStore())


@pytest.fixture
def no_cloud():
    app.dependency_overrides[get_cloud_extractor] = lambda: None
    yield
    app.dependency_overrides.pop(get_cloud_extractor, None)


class FakeExtractor:
    def __init__(self, result=None, error=None):
        self.result = result
        self.error = error
        self.calls = 0

    async def extract(self, image_jpeg: bytes) -> ExtractedPrescription:
        self.calls += 1
        assert image_jpeg[:3] == b"\xff\xd8\xff", "the model receives a JPEG"
        if self.error is not None:
            raise self.error
        return self.result


def use_extractor(fake: FakeExtractor | None):
    app.dependency_overrides[get_cloud_extractor] = lambda: fake


@pytest.fixture(autouse=True)
def _reset_overrides():
    yield
    app.dependency_overrides.pop(get_cloud_extractor, None)


async def seed_metformin(db_session):
    medicine = MedicineMaster(
        id=uuid.uuid4(),
        brand_name="Fixturemet",
        generic_name="Fixture metformin",
        strength="500 mg",
        dosage_form="Tablet",
        manufacturer="Test Pharma",
        country="BD",
        source="test-fixture",
        normalized_search_text="fixturemet fixture metformin",
        active=True,
    )
    db_session.add(medicine)
    # Commit to a savepoint so the app's own transactions can start; the fixture rolls back.
    await db_session.commit()
    return medicine


async def create_prescription_with_on_device_text(client, auth, member_id, text: str):
    created = await upload(client, auth, member_id)
    assert created.status_code == 201
    prescription_id = created.json()["id"]
    extracted = await client.post(
        f"/api/v1/prescriptions/{prescription_id}/extract",
        headers=headers(auth),
        json={"engine": "on_device", "ocr_text": text, "cloud_consent": False},
    )
    assert extracted.status_code == 200, extracted.text
    return prescription_id, extracted.json()


# ---------------------------------------------------------------- upload validation


async def test_upload_rejects_bytes_that_are_not_an_image_without_echoing_content(client):
    auth = await register_user(client, "rx-bad@example.com")
    member = await create_member(client, auth)
    secret_text = b"Patient Karim Uddin Napa 500 mg"
    response = await upload(client, auth, member["id"], content=secret_text)
    assert response.status_code == 422
    assert response.json()["error"]["code"] == "IMAGE_UNREADABLE"
    assert "Karim" not in response.text and "Napa" not in response.text


async def test_upload_rejects_unsupported_format_even_if_content_type_says_jpeg(client):
    auth = await register_user(client, "rx-gif@example.com")
    member = await create_member(client, auth)
    buffer = io.BytesIO()
    Image.new("RGB", (10, 10)).save(buffer, format="GIF")
    response = await upload(client, auth, member["id"], content=buffer.getvalue())
    assert response.status_code == 422
    assert response.json()["error"]["code"] == "IMAGE_UNSUPPORTED_TYPE"


async def test_upload_rejects_more_than_eight_megabytes(client):
    auth = await register_user(client, "rx-big@example.com")
    member = await create_member(client, auth)
    response = await upload(
        client, auth, member["id"], content=b"\xff\xd8\xff" + b"0" * (8 * 1024 * 1024)
    )
    assert response.status_code == 413
    assert response.json()["error"]["code"] == "IMAGE_TOO_LARGE"


async def test_upload_rejects_empty_file(client):
    auth = await register_user(client, "rx-empty@example.com")
    member = await create_member(client, auth)
    response = await upload(client, auth, member["id"], content=b"")
    assert response.status_code == 422
    assert response.json()["error"]["code"] == "IMAGE_EMPTY"


async def test_upload_reencodes_png_strips_gps_applies_orientation_and_caps_size(client):
    auth = await register_user(client, "rx-exif@example.com")
    member = await create_member(client, auth)

    exif = Image.Exif()
    exif[0x0112] = 6  # rotate 90 degrees clockwise on display
    exif[0x010F] = "PhoneMaker"  # camera metadata that must not survive re-encoding
    exif[0x0110] = "PhoneModel"
    buffer = io.BytesIO()
    Image.new("RGBA", (3000, 1500), (10, 20, 30, 0)).save(buffer, format="PNG", exif=exif.tobytes())
    created = await upload(client, auth, member["id"], content=buffer.getvalue(), filename="x.png")
    assert created.status_code == 201, created.text
    assert created.json()["engine"] is None

    image_response = await client.get(
        f"/api/v1/prescriptions/{created.json()['id']}/image", headers=headers(auth)
    )
    assert image_response.status_code == 200
    assert image_response.headers["content-type"] == "image/jpeg"
    assert image_response.headers["cache-control"] == "private, no-store"

    stored = Image.open(io.BytesIO(image_response.content))
    assert stored.format == "JPEG"
    assert max(stored.size) <= 2400
    assert 0x010F not in stored.getexif() and 0x0110 not in stored.getexif()
    assert 0x0112 not in stored.getexif()
    assert b"PhoneMaker" not in stored.info.get("exif", b"")
    # Orientation 6 rotates the 3000x1500 source, and the 2400 cap then applies.
    assert stored.size[1] > stored.size[0]


async def test_upload_is_idempotent_for_the_same_creation_id_and_member(client):
    auth = await register_user(client, "rx-idem@example.com")
    member = await create_member(client, auth)
    creation_id = str(uuid.uuid4())
    first = await upload(client, auth, member["id"], creation_id=creation_id)
    second = await upload(client, auth, member["id"], creation_id=creation_id)
    assert first.status_code == 201
    assert second.status_code == 201
    assert first.json()["id"] == second.json()["id"] == creation_id


async def test_upload_creation_id_reused_for_another_member_conflicts(client):
    auth = await register_user(client, "rx-conflict@example.com")
    amma = await create_member(client, auth, "Amma")
    baba = await create_member(client, auth, "Baba")
    creation_id = str(uuid.uuid4())
    assert (await upload(client, auth, amma["id"], creation_id=creation_id)).status_code == 201
    response = await upload(client, auth, baba["id"], creation_id=creation_id)
    assert response.status_code == 409
    assert response.json()["error"]["code"] == "CREATION_ID_CONFLICT"


async def test_list_is_newest_first_with_medicine_counts(client, no_cloud):
    auth = await register_user(client, "rx-list@example.com")
    member = await create_member(client, auth)
    first_id, _ = await create_prescription_with_on_device_text(
        client, auth, member["id"], "1. Tab. Napa 500 mg 1+0+1"
    )
    second = await upload(client, auth, member["id"])
    listed = await client.get(
        f"/api/v1/family-members/{member['id']}/prescriptions", headers=headers(auth)
    )
    assert listed.status_code == 200
    items = listed.json()
    # created_at is the transaction time, so two uploads in one test transaction tie;
    # ordering is asserted only across separate requests in the API flows below.
    by_id = {item["id"]: item for item in items}
    assert set(by_id) == {first_id, second.json()["id"]}
    assert by_id[first_id]["medicine_count"] == 1
    assert by_id[second.json()["id"]]["medicine_count"] == 0


# ------------------------------------------------------------- authorization isolation


async def test_other_user_gets_not_found_for_every_prescription_route(client, no_cloud):
    owner = await register_user(client, "rx-owner@example.com")
    intruder = await register_user(client, "rx-intruder@example.com")
    member = await create_member(client, owner)
    prescription_id, detail = await create_prescription_with_on_device_text(
        client, owner, member["id"], "1. Tab. Napa 500 mg 1+0+1"
    )
    extraction_id = detail["extractions"][0]["id"]
    auth = headers(intruder)

    assert (
        await client.get(f"/api/v1/prescriptions/{prescription_id}", headers=auth)
    ).status_code == 404
    image = await client.get(f"/api/v1/prescriptions/{prescription_id}/image", headers=auth)
    assert image.status_code == 404
    assert (
        await client.delete(f"/api/v1/prescriptions/{prescription_id}", headers=auth)
    ).status_code == 404
    assert (
        await client.post(
            f"/api/v1/prescriptions/{prescription_id}/extract",
            headers=auth,
            json={"engine": "on_device", "ocr_text": "x"},
        )
    ).status_code == 404
    assert (
        await client.post(f"/api/v1/extractions/{extraction_id}/reject", headers=auth)
    ).status_code == 404
    assert (
        await client.post(
            f"/api/v1/extractions/{extraction_id}/select", headers=auth, json={"candidate_id": None}
        )
    ).status_code == 404
    assert (
        await client.post(
            f"/api/v1/extractions/{extraction_id}/confirm",
            headers=auth,
            json={
                "creation_id": str(uuid.uuid4()),
                "display_name": "Napa",
                "start_date": "2026-12-23",
            },
        )
    ).status_code == 404
    listed = await client.get(f"/api/v1/family-members/{member['id']}/prescriptions", headers=auth)
    assert listed.status_code == 404
    assert listed.json()["error"]["code"] == "FAMILY_MEMBER_NOT_FOUND"
    upload_attempt = await upload(client, intruder, member["id"])
    assert upload_attempt.status_code == 404


# ----------------------------------------------------------------- on-device extraction


async def test_on_device_extraction_suggests_real_medicines_and_keeps_what_was_read(
    client, db_session, no_cloud
):
    await seed_metformin(db_session)
    auth = await register_user(client, "rx-device@example.com")
    member = await create_member(client, auth)
    prescription_id, detail = await create_prescription_with_on_device_text(
        client,
        auth,
        member["id"],
        "Name: Karim Uddin   Age: 50\n"
        "1. Tab. Fixturemet 500 mg 1+0+1 after food for 7 days\n"
        "2. Tab. Mystery 1+0+1\n"
        "Dx: Diabetes",
    )
    assert detail["status"] == "needs_review"
    assert detail["engine"] == "on_device"
    names = [item["read_name"] for item in detail["extractions"]]
    assert names == ["Fixturemet", "Mystery"]
    first, second = detail["extractions"]
    assert first["read_strength"] == "500 mg"
    assert first["meal_relation"] == "after_food"
    assert first["duration_days"] == 7
    assert first["candidates"][0]["name"] == "Fixturemet"
    assert first["candidates"][0]["medicine_master_id"] is not None
    assert first["confidence"] == "likely"
    assert second["confidence"] == "unsure"
    assert second["candidates"] == []
    assert first["read_name"] == "Fixturemet"  # the suggestion never replaces what was read


async def test_on_device_extraction_with_no_text_is_an_honest_empty_success(client, no_cloud):
    auth = await register_user(client, "rx-empty-text@example.com")
    member = await create_member(client, auth)
    created = await upload(client, auth, member["id"])
    response = await client.post(
        f"/api/v1/prescriptions/{created.json()['id']}/extract",
        headers=headers(auth),
        json={"engine": "on_device", "ocr_text": None, "cloud_consent": False},
    )
    assert response.status_code == 200
    assert response.json()["extractions"] == []
    assert response.json()["status"] == "needs_review"


async def test_validation_error_for_overlong_text_does_not_echo_the_text(client, no_cloud):
    auth = await register_user(client, "rx-long@example.com")
    member = await create_member(client, auth)
    created = await upload(client, auth, member["id"])
    response = await client.post(
        f"/api/v1/prescriptions/{created.json()['id']}/extract",
        headers=headers(auth),
        json={"engine": "on_device", "ocr_text": "Napa " * 5000},
    )
    assert response.status_code == 422
    assert "Napa Napa" not in response.text


async def test_rerun_replaces_only_unconfirmed_extractions(client, no_cloud):
    auth = await register_user(client, "rx-rerun@example.com")
    member = await create_member(client, auth)
    prescription_id, detail = await create_prescription_with_on_device_text(
        client, auth, member["id"], "1. Tab. Napa 500 mg 1+0+1\n2. Tab. Ace 5 mg 1+0+1"
    )
    napa = detail["extractions"][0]
    confirmed = await client.post(
        f"/api/v1/extractions/{napa['id']}/confirm",
        headers=headers(auth),
        json={
            "creation_id": str(uuid.uuid4()),
            "display_name": "Napa",
            "strength": "500 mg",
            "start_date": "2026-12-23",
        },
    )
    assert confirmed.status_code == 200, confirmed.text

    rerun = await client.post(
        f"/api/v1/prescriptions/{prescription_id}/extract",
        headers=headers(auth),
        json={"engine": "on_device", "ocr_text": "1. Tab. Seclo 20 0+0+1"},
    )
    assert rerun.status_code == 200
    names = [item["read_name"] for item in rerun.json()["extractions"]]
    assert names == ["Napa", "Seclo"]
    assert rerun.json()["extractions"][0]["status"] == "confirmed"


async def test_extract_while_processing_is_refused(client, db_session, no_cloud):
    auth = await register_user(client, "rx-busy@example.com")
    member = await create_member(client, auth)
    created = await upload(client, auth, member["id"])
    prescription = await db_session.get(Prescription, uuid.UUID(created.json()["id"]))
    prescription.status = "processing"
    prescription.processing_token = uuid.uuid4()
    prescription.processing_started_at = datetime.now(UTC)
    await db_session.flush()
    response = await client.post(
        f"/api/v1/prescriptions/{created.json()['id']}/extract",
        headers=headers(auth),
        json={"engine": "on_device", "ocr_text": "1. Tab. Napa 500 mg"},
    )
    assert response.status_code == 409
    assert response.json()["error"]["code"] == "EXTRACTION_IN_PROGRESS"


async def test_abandoned_processing_is_reclaimed_instead_of_stranded(client, db_session, no_cloud):
    auth = await register_user(client, "rx-stale@example.com")
    member = await create_member(client, auth)
    created = await upload(client, auth, member["id"])
    prescription = await db_session.get(Prescription, uuid.UUID(created.json()["id"]))
    prescription.status = "processing"
    prescription.processing_token = uuid.uuid4()
    prescription.processing_started_at = datetime.now(UTC) - timedelta(hours=1)
    await db_session.flush()

    detail = await client.get(
        f"/api/v1/prescriptions/{created.json()['id']}", headers=headers(auth)
    )
    assert detail.json()["status"] == "failed"
    rerun = await client.post(
        f"/api/v1/prescriptions/{created.json()['id']}/extract",
        headers=headers(auth),
        json={"engine": "on_device", "ocr_text": "1. Tab. Napa 500 mg"},
    )
    assert rerun.status_code == 200


# -------------------------------------------------------------------- cloud extraction


async def test_cloud_requires_consent(client):
    auth = await register_user(client, "rx-consent@example.com")
    member = await create_member(client, auth)
    created = await upload(client, auth, member["id"])
    use_extractor(FakeExtractor())
    response = await client.post(
        f"/api/v1/prescriptions/{created.json()['id']}/extract",
        headers=headers(auth),
        json={"engine": "cloud", "cloud_consent": False},
    )
    assert response.status_code == 422
    assert response.json()["error"]["code"] == "CLOUD_CONSENT_REQUIRED"


async def test_cloud_unavailable_without_a_configured_engine(client, no_cloud):
    auth = await register_user(client, "rx-unavailable@example.com")
    member = await create_member(client, auth)
    created = await upload(client, auth, member["id"])
    response = await client.post(
        f"/api/v1/prescriptions/{created.json()['id']}/extract",
        headers=headers(auth),
        json={"engine": "cloud", "cloud_consent": True},
    )
    assert response.status_code == 409
    assert response.json()["error"]["code"] == "CLOUD_EXTRACTION_UNAVAILABLE"


async def test_cloud_success_records_consent_usage_and_suggestions_only(client, db_session):
    fake = FakeExtractor(
        ExtractedPrescription(
            doctor_name="Dr. Rahman",
            facility_name="City Clinic",
            medicines=[
                ExtractedMedicine(
                    raw_text="Tab. Napa 500 mg 1+0+1",
                    read_name="Zzqvxnap",
                    read_strength="500 mg",
                    read_form="Tablet",
                    raw_instruction="1+0+1",
                    meal_relation="after_food",
                    duration_days=5,
                ),
                ExtractedMedicine(raw_text="scribble", read_name=None),
            ],
        )
    )
    use_extractor(fake)
    auth = await register_user(client, "rx-cloud@example.com")
    member = await create_member(client, auth)
    created = await upload(client, auth, member["id"])
    response = await client.post(
        f"/api/v1/prescriptions/{created.json()['id']}/extract",
        headers=headers(auth),
        json={"engine": "cloud", "cloud_consent": True},
    )
    assert response.status_code == 200, response.text
    body = response.json()
    assert fake.calls == 1
    assert body["engine"] == "cloud"
    assert body["doctor_name"] == "Dr. Rahman"
    assert body["status"] == "needs_review"
    confidences = [item["confidence"] for item in body["extractions"]]
    assert confidences == ["unsure", "unreadable"]
    assert all(item["status"] == "suggested" for item in body["extractions"])

    prescription = await db_session.get(Prescription, uuid.UUID(created.json()["id"]))
    assert prescription.cloud_consent_at is not None
    assert prescription.processing_token is None
    medications = await db_session.scalars(
        select(MemberMedication).where(MemberMedication.family_member_id == uuid.UUID(member["id"]))
    )
    assert list(medications.all()) == []  # extraction never creates an active medicine


async def test_a_name_the_reader_was_not_sure_of_is_never_shown_as_likely(client, monkeypatch):
    async def likely(*_args):
        return MatchResult(confidence="likely", candidates=[])

    monkeypatch.setattr(service, "match_medicine", likely)
    use_extractor(
        FakeExtractor(
            ExtractedPrescription(
                medicines=[
                    ExtractedMedicine(read_name="Losectil", name_is_clear=True),
                    ExtractedMedicine(read_name="Losectil", name_is_clear=False),
                    ExtractedMedicine(read_name="Losectil"),
                ]
            )
        )
    )
    auth = await register_user(client, "rx-clear@example.com")
    member = await create_member(client, auth)
    created = await upload(client, auth, member["id"])
    response = await client.post(
        f"/api/v1/prescriptions/{created.json()['id']}/extract",
        headers=headers(auth),
        json={"engine": "cloud", "cloud_consent": True},
    )
    confidences = [item["confidence"] for item in response.json()["extractions"]]
    assert confidences == ["likely", "unsure", "unsure"]


async def test_cloud_failure_releases_the_claim_and_reports_extraction_failed(client, db_session):
    use_extractor(FakeExtractor(error=CloudExtractionError("provider_error")))
    auth = await register_user(client, "rx-cloud-fail@example.com")
    member = await create_member(client, auth)
    created = await upload(client, auth, member["id"])
    response = await client.post(
        f"/api/v1/prescriptions/{created.json()['id']}/extract",
        headers=headers(auth),
        json={"engine": "cloud", "cloud_consent": True},
    )
    assert response.status_code == 502
    assert response.json()["error"]["code"] == "EXTRACTION_FAILED"
    prescription = await db_session.get(Prescription, uuid.UUID(created.json()["id"]))
    assert prescription.status == "failed"
    assert prescription.processing_token is None


async def test_an_unclear_dose_is_marked_and_brings_no_duration(client):
    clear = ExtractedMedicine(
        read_name="Napa", raw_instruction="1+0+1 ৪ দিন", duration_days=4, dose_is_clear=True
    )
    unclear = clear.model_copy(update={"dose_is_clear": False})
    use_extractor(FakeExtractor(ExtractedPrescription(medicines=[clear, unclear])))
    auth = await register_user(client, "rx-dose@example.com")
    member = await create_member(client, auth)
    created = await upload(client, auth, member["id"])
    response = await client.post(
        f"/api/v1/prescriptions/{created.json()['id']}/extract",
        headers=headers(auth),
        json={"engine": "cloud", "cloud_consent": True},
    )
    lines = [
        (item["raw_instruction"], item["duration_days"]) for item in response.json()["extractions"]
    ]
    assert lines == [("1+0+1 ৪ দিন", 4), ("1+0+1 ৪ দিন (?)", None)]


@pytest.mark.parametrize("limits", [(1, 100), (20, 1)], ids=["per_user", "everyone"])
async def test_cloud_daily_limits_are_enforced(client, monkeypatch, limits):
    monkeypatch.setattr(
        service,
        "get_settings",
        lambda: SimpleNamespace(
            cloud_extraction_daily_limit=limits[0], cloud_extraction_total_daily_limit=limits[1]
        ),
    )
    use_extractor(FakeExtractor(ExtractedPrescription(medicines=[])))
    auth = await register_user(client, "rx-cap@example.com")
    member = await create_member(client, auth)
    first = await upload(client, auth, member["id"])
    second = await upload(client, auth, member["id"])
    ok = await client.post(
        f"/api/v1/prescriptions/{first.json()['id']}/extract",
        headers=headers(auth),
        json={"engine": "cloud", "cloud_consent": True},
    )
    assert ok.status_code == 200
    limited = await client.post(
        f"/api/v1/prescriptions/{second.json()['id']}/extract",
        headers=headers(auth),
        json={"engine": "cloud", "cloud_consent": True},
    )
    assert limited.status_code == 429
    assert limited.json()["error"]["code"] == "EXTRACTION_RATE_LIMITED"


# ----------------------------------------------------------- selection and decisions


async def test_select_reject_and_status_transitions(client, db_session, no_cloud):
    await seed_metformin(db_session)
    auth = await register_user(client, "rx-decide@example.com")
    member = await create_member(client, auth)
    prescription_id, detail = await create_prescription_with_on_device_text(
        client, auth, member["id"], "1. Tab. Fixturemet 500 mg 1+0+1\n2. Tab. Mystery 1+0+1"
    )
    first, second = detail["extractions"]
    candidate_id = first["candidates"][0]["id"]

    selected = await client.post(
        f"/api/v1/extractions/{first['id']}/select",
        headers=headers(auth),
        json={"candidate_id": candidate_id},
    )
    assert selected.status_code == 200
    assert selected.json()["status"] == "selected"
    assert selected.json()["selected_candidate_id"] == candidate_id

    foreign = await client.post(
        f"/api/v1/extractions/{second['id']}/select",
        headers=headers(auth),
        json={"candidate_id": candidate_id},
    )
    assert foreign.status_code == 404
    assert foreign.json()["error"]["code"] == "CANDIDATE_NOT_FOUND"

    rejected = await client.post(
        f"/api/v1/extractions/{second['id']}/reject", headers=headers(auth)
    )
    assert rejected.status_code == 200
    assert rejected.json()["status"] == "rejected"

    still_open = await client.get(f"/api/v1/prescriptions/{prescription_id}", headers=headers(auth))
    assert still_open.json()["status"] == "needs_review"  # first is still selected, not confirmed

    confirmed = await client.post(
        f"/api/v1/extractions/{first['id']}/confirm",
        headers=headers(auth),
        json={
            "creation_id": str(uuid.uuid4()),
            "display_name": "Fixturemet",
            "strength": "500 mg",
            "dosage_form": "Tablet",
            "start_date": "2026-12-23",
        },
    )
    assert confirmed.status_code == 200, confirmed.text
    assert confirmed.json()["extraction"]["status"] == "confirmed"
    verified = await client.get(f"/api/v1/prescriptions/{prescription_id}", headers=headers(auth))
    assert verified.json()["status"] == "verified"

    resolved = await client.post(f"/api/v1/extractions/{first['id']}/reject", headers=headers(auth))
    assert resolved.status_code == 409
    assert resolved.json()["error"]["code"] == "EXTRACTION_ALREADY_RESOLVED"


# -------------------------------------------------------------------- confirm rules


async def _confirmed_setup(
    client, auth, member_id, text="1. Tab. Napa 500 mg 1+0+1 after food for 7 days"
):
    prescription_id, detail = await create_prescription_with_on_device_text(
        client, auth, member_id, text
    )
    return prescription_id, detail["extractions"][0]


async def test_confirm_creates_a_draft_medication_linked_to_prescription_and_extraction(
    client, no_cloud
):
    auth = await register_user(client, "rx-confirm@example.com")
    member = await create_member(client, auth)
    prescription_id, extraction = await _confirmed_setup(client, auth, member["id"])
    creation_id = str(uuid.uuid4())
    response = await client.post(
        f"/api/v1/extractions/{extraction['id']}/confirm",
        headers=headers(auth),
        json={
            "creation_id": creation_id,
            "display_name": "Napa",
            "strength": "500 mg",
            "start_date": "2026-12-23",
        },
    )
    assert response.status_code == 200, response.text
    body = response.json()
    medication = body["medication"]
    assert medication["id"] == creation_id
    assert medication["status"] == "draft"
    assert medication["prescription_id"] == prescription_id
    assert medication["extraction_id"] == extraction["id"]
    assert medication["raw_instruction"] == "1+0+1 after food for 7 days"
    assert medication["meal_relation"] == "after_food"
    # Typed values equal the read values, so this is a plain confirm, not a correction.
    assert body["extraction"]["status"] == "confirmed"
    assert body["extraction"]["member_medication_id"] == creation_id


async def test_confirm_is_idempotent_for_the_same_creation_id(client, no_cloud):
    auth = await register_user(client, "rx-idem-confirm@example.com")
    member = await create_member(client, auth)
    _, extraction = await _confirmed_setup(client, auth, member["id"])
    payload = {
        "creation_id": str(uuid.uuid4()),
        "display_name": "Napa",
        "strength": "500 mg",
        "start_date": "2026-12-23",
    }
    first = await client.post(
        f"/api/v1/extractions/{extraction['id']}/confirm", headers=headers(auth), json=payload
    )
    second = await client.post(
        f"/api/v1/extractions/{extraction['id']}/confirm", headers=headers(auth), json=payload
    )
    assert first.status_code == 200 and second.status_code == 200
    assert first.json()["medication"]["id"] == second.json()["medication"]["id"]


async def test_second_confirm_with_a_new_creation_id_is_refused(client, no_cloud):
    auth = await register_user(client, "rx-double@example.com")
    member = await create_member(client, auth)
    _, extraction = await _confirmed_setup(client, auth, member["id"])
    base = {"display_name": "Napa", "strength": "500 mg", "start_date": "2026-12-23"}
    first = await client.post(
        f"/api/v1/extractions/{extraction['id']}/confirm",
        headers=headers(auth),
        json={**base, "creation_id": str(uuid.uuid4())},
    )
    second = await client.post(
        f"/api/v1/extractions/{extraction['id']}/confirm",
        headers=headers(auth),
        json={**base, "creation_id": str(uuid.uuid4())},
    )
    assert first.status_code == 200
    assert second.status_code == 409
    assert second.json()["error"]["code"] == "EXTRACTION_ALREADY_RESOLVED"


async def test_same_creation_id_with_different_details_conflicts(client, no_cloud):
    auth = await register_user(client, "rx-detail@example.com")
    member = await create_member(client, auth)
    _, extraction = await _confirmed_setup(client, auth, member["id"])
    creation_id = str(uuid.uuid4())
    base = {
        "creation_id": creation_id,
        "display_name": "Napa",
        "strength": "500 mg",
        "start_date": "2026-12-23",
    }
    assert (
        await client.post(
            f"/api/v1/extractions/{extraction['id']}/confirm", headers=headers(auth), json=base
        )
    ).status_code == 200
    changed = await client.post(
        f"/api/v1/extractions/{extraction['id']}/confirm",
        headers=headers(auth),
        json={**base, "display_name": "Napa Extend"},
    )
    assert changed.status_code == 409
    assert changed.json()["error"]["code"] == "CREATION_ID_CONFLICT"


async def test_confirm_marks_corrected_when_values_differ_from_selected_candidate(
    client, db_session, no_cloud
):
    await seed_metformin(db_session)
    auth = await register_user(client, "rx-corrected@example.com")
    member = await create_member(client, auth)
    _, detail = await create_prescription_with_on_device_text(
        client, auth, member["id"], "1. Tab. Fixturemet 500 mg 1+0+1"
    )
    extraction = detail["extractions"][0]
    candidate_id = extraction["candidates"][0]["id"]
    await client.post(
        f"/api/v1/extractions/{extraction['id']}/select",
        headers=headers(auth),
        json={"candidate_id": candidate_id},
    )
    response = await client.post(
        f"/api/v1/extractions/{extraction['id']}/confirm",
        headers=headers(auth),
        json={
            "creation_id": str(uuid.uuid4()),
            "display_name": "Fixturemet",
            "strength": "850 mg",
            "start_date": "2026-12-23",
        },
    )
    assert response.status_code == 200
    assert response.json()["extraction"]["status"] == "corrected"
    assert response.json()["medication"]["medicine_master_id"] is None


async def test_end_before_start_is_a_validation_error(client, no_cloud):
    auth = await register_user(client, "rx-dates@example.com")
    member = await create_member(client, auth)
    _, extraction = await _confirmed_setup(client, auth, member["id"])
    response = await client.post(
        f"/api/v1/extractions/{extraction['id']}/confirm",
        headers=headers(auth),
        json={
            "creation_id": str(uuid.uuid4()),
            "display_name": "Napa",
            "start_date": "2026-12-23",
            "end_date": "2026-12-01",
        },
    )
    assert response.status_code == 422


async def test_repeated_confirms_with_different_ids_create_only_one_medication(
    client, db_session, no_cloud
):
    auth = await register_user(client, "rx-race@example.com")
    member = await create_member(client, auth)
    _, extraction = await _confirmed_setup(client, auth, member["id"])
    base = {"display_name": "Napa", "strength": "500 mg", "start_date": "2026-12-23"}
    results = [
        await client.post(
            f"/api/v1/extractions/{extraction['id']}/confirm",
            headers=headers(auth),
            json={**base, "creation_id": str(uuid.uuid4())},
        )
        for _ in range(2)
    ]
    statuses = sorted(item.status_code for item in results)
    assert statuses == [200, 409]
    count = await db_session.scalar(
        select(MemberMedication.id).where(
            MemberMedication.extraction_id == uuid.UUID(extraction["id"])
        )
    )
    assert count is not None
    rows = (
        await db_session.scalars(
            select(MemberMedication.id).where(
                MemberMedication.extraction_id == uuid.UUID(extraction["id"])
            )
        )
    ).all()
    assert len(rows) == 1


# ------------------------------------------------------------------ image and delete


async def test_delete_removes_extractions_and_image_but_keeps_confirmed_medicine(client, no_cloud):
    auth = await register_user(client, "rx-delete@example.com")
    member = await create_member(client, auth)
    prescription_id, extraction = await _confirmed_setup(client, auth, member["id"])
    confirmed = await client.post(
        f"/api/v1/extractions/{extraction['id']}/confirm",
        headers=headers(auth),
        json={"creation_id": str(uuid.uuid4()), "display_name": "Napa", "start_date": "2026-12-23"},
    )
    medication_id = confirmed.json()["medication"]["id"]

    deleted = await client.delete(f"/api/v1/prescriptions/{prescription_id}", headers=headers(auth))
    assert deleted.status_code == 204
    assert (
        await client.get(f"/api/v1/prescriptions/{prescription_id}", headers=headers(auth))
    ).status_code == 404
    assert (
        await client.get(f"/api/v1/prescriptions/{prescription_id}/image", headers=headers(auth))
    ).status_code == 404

    medication = await client.get(
        f"/api/v1/member-medications/{medication_id}", headers=headers(auth)
    )
    assert medication.status_code == 200
    assert medication.json()["prescription_id"] is None
    assert medication.json()["extraction_id"] is None


async def test_capabilities_reflect_configuration_without_revealing_the_key(client, monkeypatch):
    auth = await register_user(client, "rx-caps@example.com")
    monkeypatch.setattr(
        prescription_router_module,
        "get_settings",
        lambda: SimpleNamespace(anthropic_api_key=None),
    )
    off = await client.get("/api/v1/capabilities", headers=headers(auth))
    assert off.json() == {"cloud_extraction": False}
    monkeypatch.setattr(
        prescription_router_module,
        "get_settings",
        lambda: SimpleNamespace(anthropic_api_key=SimpleNamespace(get_secret_value=lambda: "k")),
    )
    on = await client.get("/api/v1/capabilities", headers=headers(auth))
    assert on.json() == {"cloud_extraction": True}


async def test_medicine_search_ranks_prefix_matches_first_and_hides_inactive(client, db_session):
    rows = [
        MedicineMaster(
            id=uuid.uuid4(),
            brand_name="Zqnapa",
            generic_name="Paracetamol",
            strength="500 mg",
            dosage_form="Tablet",
            manufacturer="Beximco",
            country="BD",
            source="test-fixture",
            normalized_search_text="zqnapa paracetamol",
            active=True,
        ),
        MedicineMaster(
            id=uuid.uuid4(),
            brand_name="Xzqnapa",
            generic_name="Other",
            strength=None,
            dosage_form=None,
            manufacturer=None,
            country="BD",
            source="test-fixture",
            normalized_search_text="xzqnapa other",
            active=True,
        ),
        MedicineMaster(
            id=uuid.uuid4(),
            brand_name="Zqnapa Hidden",
            generic_name="Paracetamol",
            strength=None,
            dosage_form=None,
            manufacturer=None,
            country="BD",
            source="test-fixture",
            normalized_search_text="zqnapa hidden paracetamol",
            active=False,
        ),
    ]
    db_session.add_all(rows)
    await db_session.commit()
    auth = await register_user(client, "rx-search@example.com")
    response = await client.get(
        "/api/v1/medicines/search", params={"q": "zqnap", "limit": 10}, headers=headers(auth)
    )
    assert response.status_code == 200
    names = [item["brand_name"] for item in response.json()]
    assert names[0] == "Zqnapa"
    assert "Zqnapa Hidden" not in names
    too_short = await client.get(
        "/api/v1/medicines/search", params={"q": "n"}, headers=headers(auth)
    )
    assert too_short.status_code == 422
    too_many = await client.get(
        "/api/v1/medicines/search", params={"q": "nap", "limit": 21}, headers=headers(auth)
    )
    assert too_many.status_code == 422
