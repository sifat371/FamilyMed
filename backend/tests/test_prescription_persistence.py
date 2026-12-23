"""Seed idempotency, account deletion of prescription data, and real concurrent confirms.

These tests commit to the test database (the rolled-back fixture cannot show concurrency),
so every test cleans up the rows it created.
"""

import asyncio
import csv
import gzip
import io
import uuid
from pathlib import Path

from httpx import ASGITransport, AsyncClient
from PIL import Image
from sqlalchemy import delete, func, select

from app.auth.account_deletion import delete_account
from app.config import get_settings
from app.db import async_session_factory
from app.main import app
from app.medications import seed
from app.medications.models import MedicineMaster, MemberMedication
from app.prescriptions import service
from app.prescriptions.models import Prescription
from app.prescriptions.storage import DatabaseImageStore
from app.users.models import User


def _write_csv_gz(path: Path, rows: list[list[str]]) -> None:
    header = ["brand_name", "generic_name", "strength", "dosage_form", "manufacturer"]
    with gzip.open(path, mode="wt", encoding="utf-8", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(header)
        writer.writerows(rows)


def jpeg_bytes() -> bytes:
    buffer = io.BytesIO()
    Image.new("RGB", (120, 160), (200, 200, 200)).save(buffer, format="JPEG")
    return buffer.getvalue()


async def _api(client: AsyncClient, method: str, url: str, token: str | None = None, **kwargs):
    headers = {"Authorization": f"Bearer {token}"} if token else {}
    return await client.request(method, url, headers=headers, **kwargs)


async def _register(client: AsyncClient, email: str) -> str:
    response = await client.post(
        "/api/v1/auth/register",
        json={"name": "Race", "email": email, "password": "password123"},
    )
    assert response.status_code == 201
    return response.json()["access_token"]


async def _purge_user(email: str) -> None:
    async with async_session_factory() as session:
        user = await session.scalar(select(User).where(User.email == email))
        if user is not None:
            await delete_account(session, user, password="password123")


# ------------------------------------------------------------------------------ seed


async def test_seed_loads_once_skips_on_rerun_and_drops_incomplete_rows(tmp_path):
    version = f"test-{uuid.uuid4()}"
    path = tmp_path / "medicines.csv.gz"
    _write_csv_gz(
        path,
        [
            ["Seedtest Alpha", "Seedgeneric Alpha", "10 mg", "Tablet", "Maker A"],
            [
                "Seedtest Alpha",
                "Seedgeneric Alpha",
                "10 mg",
                "Tablet",
                "Maker A",
            ],  # exact duplicate
            ["Seedtest Beta", "", "20 mg", "Capsule", "Maker B"],  # missing generic: skipped
            ["", "Seedgeneric Gamma", "5 mg", "Syrup", "Maker C"],  # missing brand: skipped
            ["Seedtest Delta", "Seedgeneric Delta", "", "", ""],
        ],
    )
    try:
        first = await seed.seed_medicines(async_session_factory, path=path, version=version)
        second = await seed.seed_medicines(async_session_factory, path=path, version=version)
        assert first == 3  # duplicate row is deduplicated by its deterministic id
        assert second == 0
        async with async_session_factory() as session:
            count = await session.scalar(
                select(func.count())
                .select_from(MedicineMaster)
                .where(MedicineMaster.source == f"{seed.SOURCE_NAME}:{version}")
            )
        assert count == 2
    finally:
        async with async_session_factory() as session:
            await session.execute(
                delete(MedicineMaster).where(
                    MedicineMaster.source == f"{seed.SOURCE_NAME}:{version}"
                )
            )
            await session.commit()


def test_medicine_ids_are_deterministic_and_version_scoped():
    first = seed.medicine_id("v1", "Brand", "Generic", "5 mg", "Tablet", "Maker")
    assert first == seed.medicine_id("v1", "Brand", "Generic", "5 mg", "Tablet", "Maker")
    assert first != seed.medicine_id("v2", "Brand", "Generic", "5 mg", "Tablet", "Maker")


def test_bundled_dataset_is_allopathic_trimmed_and_has_no_price_columns():
    with gzip.open(seed.DATA_FILE, mode="rt", encoding="utf-8", newline="") as handle:
        reader = csv.reader(handle)
        header = next(reader)
        rows = list(reader)
    assert header == ["brand_name", "generic_name", "strength", "dosage_form", "manufacturer"]
    assert len(rows) > 15000
    assert all(row[0] and row[1] for row in rows)


# ------------------------------------------------------------- account deletion


async def test_account_deletion_removes_prescriptions_images_and_local_files(
    client, db_session, monkeypatch, tmp_path
):
    # Both upload and deletion resolve the local directory from settings.
    monkeypatch.setattr(get_settings(), "prescription_local_dir", str(tmp_path / "photos"))
    monkeypatch.setattr(get_settings(), "prescription_storage", "local")
    response = await client.post(
        "/api/v1/auth/register",
        json={"name": "Deleter", "email": "rx-erase@example.com", "password": "password123"},
    )
    token = response.json()["access_token"]
    headers = {"Authorization": f"Bearer {token}"}
    member = (
        await client.post(
            "/api/v1/family-members",
            headers=headers,
            json={
                "name": "Amma",
                "relationship": "mother",
                "preferred_language": "bn",
                "timezone": "Asia/Dhaka",
            },
        )
    ).json()
    upload = await client.post(
        f"/api/v1/family-members/{member['id']}/prescriptions",
        headers=headers,
        data={"creation_id": str(uuid.uuid4())},
        files={"image": ("rx.jpg", jpeg_bytes(), "image/jpeg")},
    )
    prescription_id = uuid.UUID(upload.json()["id"])
    file_path = tmp_path / "photos" / f"{prescription_id}.jpg"
    assert file_path.exists()

    user = await db_session.scalar(select(User).where(User.email == "rx-erase@example.com"))
    await delete_account(db_session, user, password="password123")

    assert not file_path.exists()
    assert (
        await db_session.scalar(select(Prescription.id).where(Prescription.id == prescription_id))
        is None
    )


# ------------------------------------------------------------------ real concurrency


async def test_concurrent_confirms_on_committed_data_create_exactly_one_medication(monkeypatch):
    monkeypatch.setattr(service, "configured_store", lambda: DatabaseImageStore())
    app.dependency_overrides.clear()
    email = f"race-{uuid.uuid4().hex[:8]}@example.com"
    transport = ASGITransport(app=app)
    async with AsyncClient(transport=transport, base_url="http://test") as client:
        try:
            token = await _register(client, email)
            member = (
                await _api(
                    client,
                    "POST",
                    "/api/v1/family-members",
                    token,
                    json={
                        "name": "Amma",
                        "relationship": "mother",
                        "preferred_language": "bn",
                        "timezone": "Asia/Dhaka",
                    },
                )
            ).json()
            created = await _api(
                client,
                "POST",
                f"/api/v1/family-members/{member['id']}/prescriptions",
                token,
                data={"creation_id": str(uuid.uuid4())},
                files={"image": ("rx.jpg", jpeg_bytes(), "image/jpeg")},
            )
            prescription_id = created.json()["id"]
            extracted = await _api(
                client,
                "POST",
                f"/api/v1/prescriptions/{prescription_id}/extract",
                token,
                json={"engine": "on_device", "ocr_text": "1. Tab. Napa 500 mg 1+0+1"},
            )
            extraction_id = extracted.json()["extractions"][0]["id"]
            base = {"display_name": "Napa", "strength": "500 mg", "start_date": "2026-12-23"}

            # Two different creation ids race for one extraction: exactly one may win.
            results = await asyncio.gather(
                *(
                    _api(
                        client,
                        "POST",
                        f"/api/v1/extractions/{extraction_id}/confirm",
                        token,
                        json={**base, "creation_id": str(uuid.uuid4())},
                    )
                    for _ in range(2)
                )
            )
            assert sorted(item.status_code for item in results) == [200, 409]

            async with async_session_factory() as session:
                medication_count = await session.scalar(
                    select(func.count())
                    .select_from(MemberMedication)
                    .where(MemberMedication.extraction_id == uuid.UUID(extraction_id))
                )
            assert medication_count == 1

            # The same creation id raced twice is idempotent: both calls return one medication.
            second_upload = await _api(
                client,
                "POST",
                f"/api/v1/family-members/{member['id']}/prescriptions",
                token,
                data={"creation_id": str(uuid.uuid4())},
                files={"image": ("rx2.jpg", jpeg_bytes(), "image/jpeg")},
            )
            second_read = await _api(
                client,
                "POST",
                f"/api/v1/prescriptions/{second_upload.json()['id']}/extract",
                token,
                json={"engine": "on_device", "ocr_text": "1. Tab. Ace 5 mg 1+0+1"},
            )
            second_extraction = second_read.json()["extractions"][0]["id"]
            same_id = str(uuid.uuid4())
            same = await asyncio.gather(
                *(
                    _api(
                        client,
                        "POST",
                        f"/api/v1/extractions/{second_extraction}/confirm",
                        token,
                        json={**base, "creation_id": same_id},
                    )
                    for _ in range(2)
                )
            )
            assert [item.status_code for item in same] == [200, 200]
            assert {item.json()["medication"]["id"] for item in same} == {same_id}
        finally:
            await _purge_user(email)
