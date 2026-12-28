from uuid import UUID

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.common.errors import ApiError
from app.families.access import member_access
from app.families.models import FamilyMember
from app.families.repository import require_accessible_member
from app.medications.models import MemberMedication


async def list_member_medications(
    session: AsyncSession,
    user_id: UUID,
    member_id: UUID,
) -> list[MemberMedication]:
    await require_accessible_member(session, user_id, member_id)
    result = await session.scalars(
        select(MemberMedication)
        .where(MemberMedication.family_member_id == member_id)
        .order_by(MemberMedication.created_at, MemberMedication.id)
    )
    return list(result.all())


async def require_writable_member(
    session: AsyncSession,
    user_id: UUID,
    member_id: UUID,
) -> FamilyMember:
    return await require_accessible_member(
        session,
        user_id,
        member_id,
        for_write=True,
    )


async def require_accessible_medication(
    session: AsyncSession,
    user_id: UUID,
    medication_id: UUID,
    *,
    for_write: bool = False,
) -> MemberMedication:
    medication = await session.scalar(
        select(MemberMedication)
        .join(FamilyMember, FamilyMember.id == MemberMedication.family_member_id)
        .where(
            MemberMedication.id == medication_id,
            member_access(user_id, for_write=for_write),
        )
    )
    if medication is None:
        raise ApiError(
            404,
            "MEDICATION_NOT_FOUND",
            "Medication was not found.",
        )
    return medication
