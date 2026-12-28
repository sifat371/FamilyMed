"""Authenticated, password-confirmed account erasure.

What this person owns is erased. In families of other people only their access and their
name go; the records stay with the family.
"""

from sqlalchemy import delete, or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.auth.security import verify_password
from app.common.errors import ApiError
from app.doses.models import DoseLog, ScheduledDose
from app.families.models import Family, FamilyMember, FamilyMembership
from app.families.sharing import end_membership
from app.medications.models import MemberMedication
from app.notifications.models import NotificationPreference
from app.prescriptions.models import CloudExtractionUsage, Prescription
from app.prescriptions.storage import LOCAL, build_store
from app.schedules.models import MedicationSchedule, ScheduleTime
from app.users.models import User


async def delete_account(
    session: AsyncSession,
    user: User,
    password: str | None = None,
    *,
    google_subject: str | None = None,
) -> None:
    """Erase account-owned care records in a single transaction.

    A family that others still use is never erased with them inside: its owner first hands
    it over or removes the others, both of which the app offers.
    """

    password_confirmed = (
        password is not None
        and user.password_hash is not None
        and verify_password(password, user.password_hash)
    )
    google_confirmed = google_subject is not None and google_subject == user.google_subject
    if not password_confirmed and not google_confirmed:
        raise ApiError(401, "INVALID_CREDENTIALS", "Could not verify account ownership.")

    family_ids = select(Family.id).where(Family.created_by_user_id == user.id)
    member_ids = select(FamilyMember.id).where(FamilyMember.family_id.in_(family_ids))
    medication_ids = select(MemberMedication.id).where(
        MemberMedication.family_member_id.in_(member_ids)
    )
    schedule_ids = select(MedicationSchedule.id).where(
        MedicationSchedule.member_medication_id.in_(medication_ids)
    )
    dose_ids = select(ScheduledDose.id).where(ScheduledDose.family_member_id.in_(member_ids))

    # Never wipe a family another account belongs to.
    shared_family = await session.scalar(
        select(FamilyMembership.id).where(
            FamilyMembership.family_id.in_(family_ids),
            FamilyMembership.user_id != user.id,
        ).limit(1)
    )
    if shared_family:
        raise ApiError(
            409,
            "FAMILY_STILL_SHARED",
            "Hand your family over to somebody else, or remove the others, first.",
        )

    # Families of other people: end access there, and leave their records without a name.
    for family_id in list(
        await session.scalars(
            select(FamilyMembership.family_id).where(
                FamilyMembership.user_id == user.id,
                FamilyMembership.family_id.not_in(family_ids),
            )
        )
    ):
        await end_membership(session, user.id, family_id, ended_by=user.id)
    for written, elsewhere in (
        (MemberMedication, MemberMedication.family_member_id.not_in(member_ids)),
        (MedicationSchedule, MedicationSchedule.member_medication_id.not_in(medication_ids)),
        (Prescription, Prescription.family_member_id.not_in(member_ids)),
    ):
        await session.execute(
            update(written)
            .where(written.created_by_user_id == user.id, elsewhere)
            .values(created_by_user_id=None)
        )
    # Remove references to the user from records belonging to other owners.
    await session.execute(
        update(FamilyMember).where(FamilyMember.linked_user_id == user.id).values(
            linked_user_id=None
        )
    )
    await session.execute(
        update(DoseLog).where(DoseLog.performed_by_user_id == user.id).values(
            performed_by_user_id=None
        )
    )

    # Prescription photos and extraction records. Database cascades remove extractions,
    # candidates and stored image bytes; local files are deleted after the commit below.
    local_prescription_ids = list(
        await session.scalars(
            select(Prescription.id).where(
                Prescription.family_member_id.in_(member_ids),
                Prescription.image_storage == LOCAL,
            )
        )
    )
    await session.execute(
        delete(CloudExtractionUsage).where(CloudExtractionUsage.user_id == user.id)
    )
    await session.execute(delete(Prescription).where(Prescription.family_member_id.in_(member_ids)))

    await session.execute(delete(DoseLog).where(DoseLog.scheduled_dose_id.in_(dose_ids)))
    await session.execute(
        delete(ScheduledDose).where(ScheduledDose.family_member_id.in_(member_ids))
    )
    await session.execute(
        delete(ScheduleTime).where(ScheduleTime.schedule_id.in_(schedule_ids))
    )
    await session.execute(
        delete(NotificationPreference).where(
            or_(
                NotificationPreference.family_member_id.in_(member_ids),
                NotificationPreference.user_id == user.id,
            )
        )
    )
    await session.execute(
        delete(MedicationSchedule).where(MedicationSchedule.id.in_(schedule_ids))
    )
    await session.execute(
        delete(MemberMedication).where(MemberMedication.id.in_(medication_ids))
    )
    await session.execute(delete(FamilyMember).where(FamilyMember.id.in_(member_ids)))
    await session.execute(
        delete(FamilyMembership).where(
            or_(
                FamilyMembership.family_id.in_(family_ids),
                FamilyMembership.user_id == user.id,
            )
        )
    )
    await session.execute(delete(Family).where(Family.id.in_(family_ids)))
    await session.execute(delete(User).where(User.id == user.id))
    await session.commit()
    # Files go only after the rows are gone, so a failed transaction never leaves
    # rows pointing at deleted photos.
    await build_store(LOCAL).remove_files(local_prescription_ids)
