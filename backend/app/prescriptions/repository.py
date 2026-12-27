from datetime import UTC, datetime, timedelta
from uuid import UUID

from sqlalchemy import Select, func, select
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import selectinload

from app.common.errors import ApiError
from app.families.models import FamilyMember, FamilyMembership
from app.prescriptions.models import (
    CloudExtractionUsage,
    ExtractionCandidate,
    Prescription,
    PrescriptionExtraction,
)
from app.users.models import User

# A cloud run that has not finished in this window is treated as abandoned.
STALE_PROCESSING_AFTER = timedelta(minutes=10)


def _membership_clauses(user_id: UUID, *, for_write: bool) -> list:
    clauses = [
        FamilyMembership.user_id == user_id,
        FamilyMembership.status == "active",
        FamilyMember.archived_at.is_(None),
    ]
    if for_write:
        clauses.append(FamilyMembership.role.in_(["owner", "caregiver"]))
    return clauses


def _scoped(statement: Select, user_id: UUID, *, for_write: bool) -> Select:
    return statement.join(FamilyMember, FamilyMember.id == Prescription.family_member_id).join(
        FamilyMembership, FamilyMembership.family_id == FamilyMember.family_id
    )


async def require_accessible_prescription(
    session: AsyncSession,
    user_id: UUID,
    prescription_id: UUID,
    *,
    for_write: bool = False,
    lock: bool = False,
) -> Prescription:
    statement = _scoped(select(Prescription), user_id, for_write=for_write).where(
        Prescription.id == prescription_id,
        *_membership_clauses(user_id, for_write=for_write),
    )
    if lock:
        statement = statement.with_for_update(of=Prescription)
    prescription = await session.scalar(statement)
    if prescription is None:
        raise ApiError(404, "PRESCRIPTION_NOT_FOUND", "Prescription was not found.")
    return prescription


async def require_accessible_extraction(
    session: AsyncSession,
    user_id: UUID,
    extraction_id: UUID,
    *,
    for_write: bool = False,
) -> PrescriptionExtraction:
    statement = (
        select(PrescriptionExtraction)
        .join(Prescription, Prescription.id == PrescriptionExtraction.prescription_id)
        .join(FamilyMember, FamilyMember.id == Prescription.family_member_id)
        .join(FamilyMembership, FamilyMembership.family_id == FamilyMember.family_id)
        .where(
            PrescriptionExtraction.id == extraction_id,
            *_membership_clauses(user_id, for_write=for_write),
        )
        .with_for_update(of=PrescriptionExtraction)
    )
    extraction = await session.scalar(statement)
    if extraction is None:
        raise ApiError(404, "EXTRACTION_NOT_FOUND", "Extraction was not found.")
    return extraction


async def lock_user(session: AsyncSession, user_id: UUID) -> None:
    """Serialize per-user cloud quota checks so concurrent requests cannot overshoot."""
    await session.execute(select(User.id).where(User.id == user_id).with_for_update())


async def count_cloud_uses_today(
    session: AsyncSession, now: datetime, *, user_id: UUID | None = None
) -> int:
    """Uses since midnight UTC by one user, or by everyone when no user is given."""
    start_of_day = now.astimezone(UTC).replace(hour=0, minute=0, second=0, microsecond=0)
    query = (
        select(func.count())
        .select_from(CloudExtractionUsage)
        .where(CloudExtractionUsage.created_at >= start_of_day)
    )
    if user_id is not None:
        query = query.where(CloudExtractionUsage.user_id == user_id)
    return int(await session.scalar(query) or 0)


async def medicine_counts(session: AsyncSession, prescription_ids: list[UUID]) -> dict[UUID, int]:
    """One grouped query for all prescriptions in a list, so no per-row counting."""
    if not prescription_ids:
        return {}
    rows = await session.execute(
        select(PrescriptionExtraction.prescription_id, func.count())
        .where(
            PrescriptionExtraction.prescription_id.in_(prescription_ids),
            PrescriptionExtraction.status != "rejected",
        )
        .group_by(PrescriptionExtraction.prescription_id)
    )
    return {prescription_id: count for prescription_id, count in rows.all()}


async def load_extractions(
    session: AsyncSession, prescription_id: UUID
) -> list[PrescriptionExtraction]:
    result = await session.scalars(
        select(PrescriptionExtraction)
        .where(PrescriptionExtraction.prescription_id == prescription_id)
        .options(selectinload(PrescriptionExtraction.candidates))
        .order_by(PrescriptionExtraction.position, PrescriptionExtraction.id)
    )
    return list(result.all())


async def load_candidates(session: AsyncSession, extraction_id: UUID) -> list[ExtractionCandidate]:
    result = await session.scalars(
        select(ExtractionCandidate)
        .where(ExtractionCandidate.extraction_id == extraction_id)
        .order_by(ExtractionCandidate.rank)
    )
    return list(result.all())


async def reload_extraction(session: AsyncSession, extraction_id: UUID) -> PrescriptionExtraction:
    extraction = await session.scalar(
        select(PrescriptionExtraction)
        .where(PrescriptionExtraction.id == extraction_id)
        .options(selectinload(PrescriptionExtraction.candidates))
        .execution_options(populate_existing=True)
    )
    if extraction is None:
        raise ApiError(404, "EXTRACTION_NOT_FOUND", "Extraction was not found.")
    return extraction
