"""Prescription workflow: upload, on-device or cloud extraction, human confirmation.

Safety rules enforced here:
* Extraction never creates an active medicine. Confirming creates a draft.
* A cloud run never holds a database transaction open during the model call.
  A crash mid-call leaves a processing token that expires and is reclaimed.
* Unreadable stays unreadable. Confirming the same extraction twice is idempotent.
"""

from __future__ import annotations

from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

from fastapi import UploadFile
from sqlalchemy import and_, delete, exists, func, or_, select, tuple_, update
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.common.errors import ApiError
from app.config import get_settings
from app.families.access import member_access
from app.families.models import FamilyMember
from app.families.repository import require_accessible_member
from app.medications.models import MemberMedication
from app.medications.repository import require_writable_member
from app.prescriptions.cloud import (
    CloudExtractor,
    ExtractedPrescription,
    clamp_text,
)
from app.prescriptions.images import normalize_prescription_image, read_upload_bounded
from app.prescriptions.matching import MatchResult, match_medicine
from app.prescriptions.models import (
    CloudExtractionUsage,
    ExtractionCandidate,
    Prescription,
    PrescriptionExtraction,
)
from app.prescriptions.parser import (
    ParsedMedicine,
    has_medicine_evidence,
    is_label_line,
    parse_prescription_text,
)
from app.prescriptions.repository import (
    STALE_PROCESSING_AFTER,
    count_cloud_uses_today,
    load_candidates,
    load_extractions,
    lock_user,
    medicine_counts,
    reload_extraction,
    require_accessible_extraction,
    require_accessible_prescription,
)
from app.prescriptions.schemas import ConfirmExtractionRequest, ExtractRequest
from app.prescriptions.storage import ImageStore, build_store, configured_store

UNRESOLVED = ("suggested", "selected")
RESOLVED_TERMINAL = ("confirmed", "corrected")


def _now() -> datetime:
    return datetime.now(UTC)


def is_processing(prescription: Prescription, now: datetime) -> bool:
    return (
        prescription.status == "processing"
        and prescription.processing_started_at is not None
        and prescription.processing_started_at > now - STALE_PROCESSING_AFTER
    )


def _reclaim_if_stale(prescription: Prescription, now: datetime) -> bool:
    if prescription.status == "processing" and not is_processing(prescription, now):
        prescription.status = "failed"
        prescription.processing_token = None
        prescription.processing_started_at = None
        return True
    return False


async def _recompute_status(session: AsyncSession, prescription: Prescription) -> None:
    rows = await session.execute(
        select(PrescriptionExtraction.status, func.count())
        .where(PrescriptionExtraction.prescription_id == prescription.id)
        .group_by(PrescriptionExtraction.status)
    )
    counts = {status: count for status, count in rows.all()}
    total = sum(counts.values())
    unresolved = sum(counts.get(status, 0) for status in UNRESOLVED)
    if total == 0 or unresolved > 0:
        prescription.status = "needs_review"
    else:
        prescription.status = "verified"


def _cloud_results_as_parsed(payload: ExtractedPrescription) -> list[ParsedMedicine]:
    items: list[ParsedMedicine] = []
    for medicine in payload.medicines[:40]:
        raw_text = clamp_text(medicine.raw_text, 500) or " ".join(
            part for part in (medicine.read_name, medicine.read_strength) if part
        )
        instruction = clamp_text(medicine.raw_instruction, 290)
        if instruction is not None and not medicine.dose_is_clear:
            # The app fills in times only from a plain pattern. With this mark it asks,
            # and shows the user what was read.
            instruction += " (?)"
        items.append(
            ParsedMedicine(
                raw_text=raw_text or "",
                read_name=clamp_text(medicine.read_name, 180),
                name_is_clear=medicine.name_is_clear,
                read_strength=clamp_text(medicine.read_strength, 80),
                read_form=clamp_text(medicine.read_form, 80),
                raw_instruction=instruction,
                # A model can copy "before food" from the line above. The words stay visible in
                # the instruction, but only a clear line fills in the answer.
                meal_relation=medicine.meal_relation if medicine.dose_is_clear else "unspecified",
                duration_days=(
                    medicine.duration_days
                    if medicine.dose_is_clear
                    and medicine.duration_days is not None
                    and 1 <= medicine.duration_days <= 3650
                    else None
                ),
            )
        )
    return items


# Below this a list entry only resembles the words on the line ("Take rest").
NAME_FOUND_SCORE = 85.0


def is_medicine_line(item: ParsedMedicine, match: MatchResult) -> bool:
    """False for advice, tests and diagnoses that a model listed as medicines.

    Any form, strength, dose or frequency keeps a line, and so does a name from the medicine
    list: leaving out a real medicine is worse than showing one line too many.
    """
    line = " ".join(
        part for part in (item.read_form, item.raw_text, item.read_strength, item.raw_instruction)
        if part
    )
    if has_medicine_evidence(line):
        return True
    if is_label_line(item.raw_text):
        return False
    if not item.read_name:
        return True  # Unreadable: the person must know that something is written there.
    if match.confidence == "likely":
        return True
    return bool(match.candidates) and match.candidates[0].score >= NAME_FOUND_SCORE


async def _replace_unconfirmed_extractions(
    session: AsyncSession,
    prescription: Prescription,
    engine: str,
    items: list[ParsedMedicine],
) -> None:
    await session.execute(
        delete(PrescriptionExtraction).where(
            PrescriptionExtraction.prescription_id == prescription.id,
            PrescriptionExtraction.status.in_(["suggested", "selected", "rejected"]),
            PrescriptionExtraction.member_medication_id.is_(None),
        )
    )
    next_position = await session.scalar(
        select(func.coalesce(func.max(PrescriptionExtraction.position), -1)).where(
            PrescriptionExtraction.prescription_id == prescription.id
        )
    )
    position = int(next_position) + 1
    for item in items:
        match = await match_medicine(session, item.read_name, item.read_strength, item.read_form)
        if engine == "cloud" and not is_medicine_line(item, match):
            continue
        extraction = PrescriptionExtraction(
            id=uuid4(),
            prescription_id=prescription.id,
            position=position,
            raw_text=item.raw_text[:2000],
            # A name the reader was not sure of is always put to the user as a question.
            confidence=(
                "unsure"
                if match.confidence == "likely" and not item.name_is_clear
                else match.confidence
            ),
            status="suggested",
            read_name=item.read_name,
            read_strength=item.read_strength,
            read_form=item.read_form,
            raw_instruction=item.raw_instruction,
            meal_relation=item.meal_relation,
            duration_days=item.duration_days,
            engine=engine,
        )
        session.add(extraction)
        await session.flush()
        for rank, candidate in enumerate(match.candidates, start=1):
            session.add(
                ExtractionCandidate(
                    id=uuid4(),
                    extraction_id=extraction.id,
                    rank=rank,
                    medicine_master_id=candidate.medicine_master_id,
                    name=candidate.name[:180],
                    strength=candidate.strength,
                    dosage_form=candidate.dosage_form,
                    generic_name=candidate.generic_name,
                    score=candidate.score,
                )
            )
        position += 1


async def _prescription_detail(session: AsyncSession, prescription: Prescription) -> dict:
    extractions = await load_extractions(session, prescription.id)
    counts = await medicine_counts(session, [prescription.id])
    ahead = None
    if prescription.status == "queued":
        ahead = await session.scalar(
            select(func.count())
            .select_from(Prescription)
            .where(
                or_(
                    Prescription.status == "processing",
                    and_(
                        Prescription.status == "queued",
                        tuple_(Prescription.cloud_consent_at, Prescription.id)
                        < tuple_(prescription.cloud_consent_at, prescription.id),
                    ),
                )
            )
        )
    return {
        "ahead": ahead,
        "prescription": prescription,
        "count": counts.get(prescription.id, 0),
        "extractions": extractions,
    }


# ---------------------------------------------------------------------------
# Upload and read
# ---------------------------------------------------------------------------


async def upload_prescription(
    session: AsyncSession,
    user_id: UUID,
    member_id: UUID,
    creation_id: UUID,
    upload: UploadFile,
    *,
    store: ImageStore | None = None,
) -> Prescription:
    await require_writable_member(session, user_id, member_id)
    existing = await session.get(Prescription, creation_id)
    if existing is not None:
        if existing.family_member_id != member_id:
            raise ApiError(
                409, "CREATION_ID_CONFLICT", "This save request was used with different details."
            )
        return existing

    raw = await read_upload_bounded(upload)
    jpeg = await normalize_prescription_image(raw)
    store = store or configured_store()
    values = {
        "id": creation_id,
        "family_member_id": member_id,
        "created_by_user_id": user_id,
        "status": "uploaded",
        "image_storage": store.name,
        "image_content_type": "image/jpeg",
        "image_bytes": len(jpeg),
    }
    # The primary key is the client's creation_id; a concurrent retry inserts nothing.
    result = await session.execute(
        pg_insert(Prescription)
        .values(**values)
        .on_conflict_do_nothing(index_elements=[Prescription.id])
        .returning(Prescription.id)
    )
    if result.scalar_one_or_none() is None:
        await session.rollback()
        existing = await session.get(Prescription, creation_id)
        if existing is None or existing.family_member_id != member_id:
            raise ApiError(
                409, "CREATION_ID_CONFLICT", "This save request was used with different details."
            )
        return existing

    try:
        await store.save(session, creation_id, jpeg, "image/jpeg")
        await session.commit()
    except Exception:
        await session.rollback()
        await store.remove_files([creation_id])
        raise
    prescription = await session.get(Prescription, creation_id)
    assert prescription is not None
    return prescription


async def list_prescriptions(
    session: AsyncSession,
    user_id: UUID,
    member_id: UUID,
) -> tuple[list[Prescription], dict[UUID, int]]:
    await require_accessible_member(session, user_id, member_id)
    result = await session.scalars(
        select(Prescription)
        .where(Prescription.family_member_id == member_id)
        .order_by(Prescription.created_at.desc(), Prescription.id)
    )
    prescriptions = list(result.all())
    now = _now()
    changed = False
    for prescription in prescriptions:
        changed = _reclaim_if_stale(prescription, now) or changed
    if changed:
        await session.commit()
    counts = await medicine_counts(session, [item.id for item in prescriptions])
    return prescriptions, counts


async def list_waiting(session: AsyncSession, user_id: UUID) -> list[tuple[Prescription, str]]:
    """Photos that are being read, or are read and wait for a person to check them."""
    rows = await session.execute(
        select(Prescription, FamilyMember.name)
        .join(FamilyMember, FamilyMember.id == Prescription.family_member_id)
        .where(
            member_access(user_id, for_write=True),
            or_(
                Prescription.status.in_(["queued", "processing"]),
                and_(
                    Prescription.status == "needs_review",
                    exists().where(
                        PrescriptionExtraction.prescription_id == Prescription.id,
                        PrescriptionExtraction.status.in_(UNRESOLVED),
                    ),
                ),
            ),
            Prescription.created_at > _now() - timedelta(days=7),
        )
        .order_by(Prescription.created_at.desc(), Prescription.id)
        .limit(5)
    )
    return [(prescription, name) for prescription, name in rows]


async def get_prescription_detail(
    session: AsyncSession, user_id: UUID, prescription_id: UUID
) -> dict:
    prescription = await require_accessible_prescription(session, user_id, prescription_id)
    if _reclaim_if_stale(prescription, _now()):
        await session.commit()
    return await _prescription_detail(session, prescription)


async def get_prescription_image(
    session: AsyncSession,
    user_id: UUID,
    prescription_id: UUID,
    *,
    store_for: ImageStore | None = None,
) -> bytes:
    prescription = await require_accessible_prescription(session, user_id, prescription_id)
    store = store_for or build_store(prescription.image_storage)
    content = await store.load(session, prescription.id)
    if content is None:
        raise ApiError(404, "PRESCRIPTION_IMAGE_NOT_FOUND", "Prescription image was not found.")
    return content


async def delete_prescription(
    session: AsyncSession,
    user_id: UUID,
    prescription_id: UUID,
) -> None:
    prescription = await require_accessible_prescription(
        session, user_id, prescription_id, for_write=True, lock=True
    )
    if is_processing(prescription, _now()):
        raise ApiError(
            409, "EXTRACTION_IN_PROGRESS", "Reading this prescription is still in progress."
        )
    storage_name = prescription.image_storage
    # Database cascades remove extractions, candidates and image rows. Confirmed medicines
    # keep their history: their prescription and extraction links become NULL.
    await session.execute(delete(Prescription).where(Prescription.id == prescription.id))
    await session.commit()
    store = build_store(storage_name)
    await store.remove_files([prescription_id])


# ---------------------------------------------------------------------------
# Extraction
# ---------------------------------------------------------------------------


async def extract_prescription(
    session: AsyncSession,
    user_id: UUID,
    prescription_id: UUID,
    payload: ExtractRequest,
    *,
    extractor: CloudExtractor | None,
) -> dict:
    prescription = await require_accessible_prescription(
        session, user_id, prescription_id, for_write=True, lock=True
    )
    now = _now()
    if prescription.status == "queued" and payload.engine == "cloud" and not payload.wait:
        return await _prescription_detail(session, prescription)  # Already in line.
    if is_processing(prescription, now):
        raise ApiError(
            409, "EXTRACTION_IN_PROGRESS", "Reading this prescription is still in progress."
        )

    if payload.engine == "cloud":
        return await _extract_cloud(session, user_id, prescription, payload, extractor, now)

    items = parse_prescription_text(payload.ocr_text or "")
    await _replace_unconfirmed_extractions(session, prescription, "on_device", items)
    _reclaim_if_stale(prescription, now)
    prescription.engine = "on_device"
    await _recompute_status(session, prescription)
    await session.commit()
    return await _prescription_detail(session, prescription)


async def _extract_cloud(
    session: AsyncSession,
    user_id: UUID,
    prescription: Prescription,
    payload: ExtractRequest,
    extractor: CloudExtractor | None,
    now: datetime,
) -> dict:
    if not payload.cloud_consent:
        raise ApiError(
            422, "CLOUD_CONSENT_REQUIRED", "Consent is needed before a photo is read in the cloud."
        )
    if extractor is None:
        raise ApiError(409, "CLOUD_EXTRACTION_UNAVAILABLE", "Cloud reading is not available.")

    # Phase 1: quota check, claim and image read, then commit. No model call inside.
    await lock_user(session, user_id)
    limit = get_settings().cloud_extraction_daily_limit
    total_limit = get_settings().cloud_extraction_total_daily_limit
    if (
        await count_cloud_uses_today(session, now, user_id=user_id) >= limit
        or await count_cloud_uses_today(session, now) >= total_limit
    ):
        await session.rollback()
        raise ApiError(
            429, "EXTRACTION_RATE_LIMITED", "The daily cloud reading limit has been reached."
        )

    session.add(CloudExtractionUsage(id=uuid4(), user_id=user_id, prescription_id=prescription.id))
    prescription.cloud_consent_at = now
    if not payload.wait:
        # The phone asks again later. One page takes about a minute, so several people at
        # once must stand in a line instead of all running out of time.
        prescription.status = "queued"
        prescription.processing_token = None
        prescription.processing_started_at = None
        await session.commit()
        return await _prescription_detail(session, prescription)
    if not await _read_claimed(session, prescription, extractor, now):
        raise ApiError(
            502, "EXTRACTION_FAILED", "The photo could not be read. Enter the medicines manually."
        )
    return await _prescription_detail(session, prescription)


async def _read_claimed(
    session: AsyncSession, prescription: Prescription, extractor: CloudExtractor, now: datetime
) -> bool:
    """Reads one locked prescription. False when it could not be read; that is saved too."""
    token = uuid4()
    prescription_id = prescription.id
    prescription.status = "processing"
    prescription.processing_token = token
    prescription.processing_started_at = now
    store = build_store(prescription.image_storage)
    image = await store.load(session, prescription_id)
    await session.commit()
    if image is None:
        await _mark_failed_if_token(session, prescription_id, token)
        return False

    # Phase 2: model call with no open transaction or connection checked out.
    try:
        result: ExtractedPrescription = await extractor.extract(image)
    except Exception:
        # Any failure, including CloudExtractionError, releases the claim. A crash
        # that skips this block is reclaimed by the stale window instead.
        await _mark_failed_if_token(session, prescription_id, token)
        return False

    # Phase 3: write results only if this run still owns the claim.
    await session.rollback()
    current = await session.scalar(
        select(Prescription)
        .where(Prescription.id == prescription_id)
        .with_for_update()
        .execution_options(populate_existing=True)
    )
    if current is None or current.processing_token != token:
        await session.rollback()
        return False

    items = _cloud_results_as_parsed(result)
    current.status = "needs_review"
    current.processing_token = None
    current.processing_started_at = None
    current.engine = "cloud"
    current.prescription_date = result.prescription_date
    current.doctor_name = clamp_text(result.doctor_name, 160)
    current.facility_name = clamp_text(result.facility_name, 160)
    await _replace_unconfirmed_extractions(session, current, "cloud", items)
    await _recompute_status(session, current)
    await session.commit()
    return True


async def read_next_in_line(
    session: AsyncSession, extractor: CloudExtractor, now: datetime
) -> bool:
    """Reads the photo that has waited longest. False when nobody waits."""
    # A server that stopped while reading leaves its photo behind. The person hears that it
    # failed and can try again; reading it by itself again could stop the server again.
    await session.execute(
        update(Prescription)
        .where(
            Prescription.status == "processing",
            Prescription.processing_started_at <= now - STALE_PROCESSING_AFTER,
        )
        .values(status="failed", processing_token=None, processing_started_at=None)
    )
    prescription = await session.scalar(
        select(Prescription)
        .where(Prescription.status == "queued")
        .order_by(Prescription.cloud_consent_at, Prescription.id)
        .limit(1)
        .with_for_update(skip_locked=True)
    )
    if prescription is None:
        await session.commit()
        return False
    await _read_claimed(session, prescription, extractor, now)
    return True


async def _mark_failed_if_token(session: AsyncSession, prescription_id: UUID, token: UUID) -> None:
    prescription = await session.scalar(
        select(Prescription).where(Prescription.id == prescription_id).with_for_update()
    )
    if prescription is not None and prescription.processing_token == token:
        prescription.status = "failed"
        prescription.processing_token = None
        prescription.processing_started_at = None
    await session.commit()


async def select_candidate(
    session: AsyncSession,
    user_id: UUID,
    extraction_id: UUID,
    candidate_id: UUID | None,
) -> PrescriptionExtraction:
    extraction = await require_accessible_extraction(
        session, user_id, extraction_id, for_write=True
    )
    if extraction.status in RESOLVED_TERMINAL or extraction.status == "rejected":
        raise ApiError(
            409, "EXTRACTION_ALREADY_RESOLVED", "This medicine has already been decided."
        )
    if candidate_id is not None:
        candidates = await load_candidates(session, extraction.id)
        if not any(candidate.id == candidate_id for candidate in candidates):
            raise ApiError(404, "CANDIDATE_NOT_FOUND", "Candidate was not found.")
    extraction.selected_candidate_id = candidate_id
    extraction.status = "selected"
    await session.commit()
    return await reload_extraction(session, extraction.id)


async def reject_extraction(
    session: AsyncSession, user_id: UUID, extraction_id: UUID
) -> PrescriptionExtraction:
    extraction = await require_accessible_extraction(
        session, user_id, extraction_id, for_write=True
    )
    if extraction.status == "rejected":
        return await reload_extraction(session, extraction.id)
    if extraction.status in RESOLVED_TERMINAL:
        raise ApiError(
            409, "EXTRACTION_ALREADY_RESOLVED", "This medicine has already been confirmed."
        )
    extraction.status = "rejected"
    prescription = await session.get(Prescription, extraction.prescription_id)
    assert prescription is not None
    await session.flush()
    await _recompute_status(session, prescription)
    await session.commit()
    return await reload_extraction(session, extraction.id)


def _same_medication(
    medication: MemberMedication, user_id: UUID, member_id: UUID, payload: ConfirmExtractionRequest
) -> bool:
    return (
        medication.created_by_user_id == user_id
        and medication.family_member_id == member_id
        and medication.display_name == payload.display_name
        and medication.strength == payload.strength
        and medication.dosage_form == payload.dosage_form
        and medication.start_date == payload.start_date
        and medication.end_date == payload.end_date
    )


async def confirm_extraction(
    session: AsyncSession,
    user_id: UUID,
    extraction_id: UUID,
    payload: ConfirmExtractionRequest,
) -> tuple[PrescriptionExtraction, MemberMedication]:
    extraction = await require_accessible_extraction(
        session, user_id, extraction_id, for_write=True
    )
    prescription = await session.get(Prescription, extraction.prescription_id)
    assert prescription is not None

    if extraction.member_medication_id is not None:
        if extraction.member_medication_id != payload.creation_id:
            raise ApiError(
                409, "EXTRACTION_ALREADY_RESOLVED", "This medicine has already been confirmed."
            )
        medication = await session.get(MemberMedication, payload.creation_id)
        if medication is None or not _same_medication(
            medication, user_id, prescription.family_member_id, payload
        ):
            raise ApiError(
                409, "CREATION_ID_CONFLICT", "This save request was used with different details."
            )
        return await reload_extraction(session, extraction.id), medication
    if extraction.status == "rejected":
        raise ApiError(409, "EXTRACTION_ALREADY_RESOLVED", "This medicine was rejected.")

    candidate = None
    if extraction.selected_candidate_id is not None:
        candidates = await load_candidates(session, extraction.id)
        candidate = next(
            (item for item in candidates if item.id == extraction.selected_candidate_id), None
        )
    corrected = candidate is not None and (
        payload.display_name != candidate.name
        or payload.strength != candidate.strength
        or payload.dosage_form != candidate.dosage_form
    )

    values = {
        "id": payload.creation_id,
        "family_member_id": prescription.family_member_id,
        "medicine_master_id": candidate.medicine_master_id if candidate and not corrected else None,
        "prescription_id": prescription.id,
        "extraction_id": extraction.id,
        "display_name": payload.display_name,
        "strength": payload.strength,
        "dosage_form": payload.dosage_form,
        "status": "draft",
        "start_date": payload.start_date,
        "end_date": payload.end_date,
        "created_by_user_id": user_id,
        "raw_instruction": extraction.raw_instruction,
        "meal_relation": extraction.meal_relation,
    }
    inserted = await session.execute(
        pg_insert(MemberMedication)
        .values(**values)
        .on_conflict_do_nothing(index_elements=[MemberMedication.id])
        .returning(MemberMedication.id)
    )
    if inserted.scalar_one_or_none() is None:
        await session.rollback()
        raise ApiError(
            409, "CREATION_ID_CONFLICT", "This save request was used with different details."
        )

    # The extraction row is locked (FOR UPDATE), so a concurrent confirm waits here and
    # then sees member_medication_id set, which makes it idempotent or conflicting.
    extraction.member_medication_id = payload.creation_id
    extraction.status = "corrected" if corrected else "confirmed"
    await session.flush()
    await _recompute_status(session, prescription)
    await session.commit()
    medication = await session.get(MemberMedication, payload.creation_id)
    assert medication is not None
    return await reload_extraction(session, extraction.id), medication
