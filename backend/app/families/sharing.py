"""Sharing a family between accounts.

Joining needs both sides: the owner makes a code, and the other person accepts it after
seeing what is shared. Both sides can end it at any time.
"""

import hashlib
import hmac
import secrets
from datetime import UTC, datetime, timedelta
from uuid import UUID

from sqlalchemy import delete, or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.auth.login_attempts import LoginAttempts
from app.care.models import PERSON_JOINED, PERSON_LEFT, REMOVED, CareEvent
from app.common.errors import ApiError
from app.config import get_settings
from app.families.access import CAREGIVER, OWNER, SELF
from app.families.models import Family, FamilyInvitation, FamilyMember, FamilyMembership
from app.families.repository import FAMILY_MEMBER_NOT_FOUND, require_accessible_member
from app.families.schemas import (
    AlertUpdate,
    FamilyPerson,
    FamilyResponse,
    InvitationCreate,
    InvitationCreated,
    InvitationPreview,
    InvitationResponse,
)
from app.notifications.models import NotificationPreference
from app.users.models import User

# No letters or digits that look alike when read aloud or written down.
ALPHABET = "23456789ABCDEFGHJKMNPQRSTUVWXYZ"
CODE_LENGTH = 8
VALID_FOR = timedelta(hours=48)
MAX_OPEN_INVITATIONS = 10
ALERT_AFTER_MINUTES = 60

wrong_codes = LoginAttempts()


async def list_families(session: AsyncSession, user_id: UUID) -> list[FamilyResponse]:
    rows = (
        await session.execute(
            select(Family, FamilyMembership.role)
            .join(FamilyMembership, FamilyMembership.family_id == Family.id)
            .where(FamilyMembership.user_id == user_id, FamilyMembership.status == "active")
            .order_by(FamilyMembership.created_at, FamilyMembership.id)
        )
    ).all()
    return [
        FamilyResponse(
            id=family.id,
            name=family.name,
            my_role=role,
            people=await _people(session, family.id),
            invitations=(
                [
                    InvitationResponse.model_validate(item)
                    for item in await _open_invitations(session, family.id)
                ]
                if role == OWNER
                else []
            ),
        )
        for family, role in rows
    ]


async def create_invitation(
    session: AsyncSession, user_id: UUID, family_id: UUID, payload: InvitationCreate
) -> InvitationCreated:
    await _require_owner(session, user_id, family_id)
    if payload.family_member_id is not None:
        member = await session.get(FamilyMember, payload.family_member_id)
        if member is None or member.family_id != family_id or member.archived_at is not None:
            raise ApiError(*FAMILY_MEMBER_NOT_FOUND)
        if member.linked_user_id is not None:
            raise _already_linked()
    # Used and old codes are of no use to anyone.
    await session.execute(
        delete(FamilyInvitation).where(
            FamilyInvitation.family_id == family_id,
            or_(
                FamilyInvitation.used_at.is_not(None),
                FamilyInvitation.expires_at <= datetime.now(UTC),
            ),
        )
    )
    if len(await _open_invitations(session, family_id)) >= MAX_OPEN_INVITATIONS:
        raise ApiError(409, "TOO_MANY_INVITATIONS", "Cancel an open invitation first.")

    code = "".join(secrets.choice(ALPHABET) for _ in range(CODE_LENGTH))
    invitation = FamilyInvitation(
        family_id=family_id,
        created_by_user_id=user_id,
        role=payload.role,
        family_member_id=payload.family_member_id,
        code_hash=_fingerprint(code),
        expires_at=datetime.now(UTC) + VALID_FOR,
    )
    session.add(invitation)
    await session.commit()
    return InvitationCreated(
        id=invitation.id,
        role=invitation.role,
        family_member_id=invitation.family_member_id,
        expires_at=invitation.expires_at,
        code=f"{code[:4]}-{code[4:]}",
    )


async def cancel_invitation(
    session: AsyncSession, user_id: UUID, family_id: UUID, invitation_id: UUID
) -> None:
    await _require_owner(session, user_id, family_id)
    await session.execute(
        delete(FamilyInvitation).where(
            FamilyInvitation.id == invitation_id,
            FamilyInvitation.family_id == family_id,
            FamilyInvitation.used_at.is_(None),
        )
    )
    await session.commit()


async def preview_invitation(
    session: AsyncSession, user_id: UUID, code: str
) -> InvitationPreview:
    invitation = await _find_invitation(session, user_id, code)
    family = await session.get(Family, invitation.family_id)
    inviter = await session.get(User, invitation.created_by_user_id)
    assert family is not None and inviter is not None  # kept by foreign keys
    names = select(FamilyMember.name).where(
        FamilyMember.family_id == family.id, FamilyMember.archived_at.is_(None)
    )
    if invitation.role == SELF:
        names = names.where(FamilyMember.id == invitation.family_member_id)
    return InvitationPreview(
        family_name=family.name,
        invited_by_name=inviter.name,
        role=invitation.role,
        people=list(await session.scalars(names.order_by(FamilyMember.created_at))),
        seen_by=[
            person.name for person in await _people(session, family.id) if person.role != SELF
        ],
        expires_at=invitation.expires_at,
    )


async def accept_invitation(session: AsyncSession, user_id: UUID, code: str) -> UUID:
    invitation = await _find_invitation(session, user_id, code, lock=True)
    # Family first, so that joining, leaving and handing over never overlap.
    await _lock_family(session, invitation.family_id)
    if await _role(session, user_id, invitation.family_id) is not None:
        raise ApiError(409, "ALREADY_IN_FAMILY", "You already belong to this family.")

    now = datetime.now(UTC)
    if invitation.role == SELF:
        member = await session.get(
            FamilyMember, invitation.family_member_id, with_for_update=True, populate_existing=True
        )
        if member is None or member.archived_at is not None:
            raise ApiError(*FAMILY_MEMBER_NOT_FOUND)
        if member.linked_user_id is not None:
            raise _already_linked()
        member.linked_user_id = user_id
        if member.alert_after_minutes is None:
            member.alert_user_id = invitation.created_by_user_id
            member.alert_after_minutes = ALERT_AFTER_MINUTES
            member.alert_from = now
        # Their own phone is the one that should ring. The others can still switch
        # their reminders on again.
        await session.execute(
            update(NotificationPreference)
            .where(NotificationPreference.family_member_id == member.id)
            .values(enabled=False)
        )
        session.add(
            NotificationPreference(user_id=user_id, family_member_id=member.id, enabled=True)
        )
    session.add(
        FamilyMembership(
            family_id=invitation.family_id,
            user_id=user_id,
            role=invitation.role,
            status="active",
        )
    )
    invitation.used_at = now
    session.add(
        CareEvent(
            kind=PERSON_JOINED,
            recipient_user_id=invitation.created_by_user_id,
            family_id=invitation.family_id,
            family_member_id=invitation.family_member_id,
            actor_user_id=user_id,
        )
    )
    family_id = invitation.family_id
    await session.commit()
    return family_id


async def remove_person(
    session: AsyncSession, user_id: UUID, family_id: UUID, person_user_id: UUID
) -> None:
    """The owner removes somebody, or somebody leaves by themselves."""
    await _lock_family(session, family_id)
    my_role = await _role(session, user_id, family_id)
    if my_role is None or (my_role != OWNER and person_user_id != user_id):
        raise _family_not_found()
    their_role = await _role(session, person_user_id, family_id)
    if their_role is None:
        raise ApiError(404, "PERSON_NOT_FOUND", "This person is not in the family.")
    if their_role == OWNER:
        raise ApiError(
            409, "OWNER_CANNOT_LEAVE", "Hand the family over to somebody else first."
        )
    await end_membership(session, person_user_id, family_id, ended_by=user_id)
    await session.commit()


async def end_membership(
    session: AsyncSession, person_user_id: UUID, family_id: UUID, *, ended_by: UUID
) -> None:
    """Takes away access and everything that depended on it. The caller commits."""
    members = select(FamilyMember.id).where(FamilyMember.family_id == family_id)
    await session.execute(
        delete(FamilyMembership).where(
            FamilyMembership.family_id == family_id, FamilyMembership.user_id == person_user_id
        )
    )
    owner_id = await owner_of(session, family_id)
    # Without their own phone the reminders go back to the one who runs the family.
    own_records = list(
        await session.scalars(
            select(FamilyMember.id).where(
                FamilyMember.family_id == family_id,
                FamilyMember.linked_user_id == person_user_id,
            )
        )
    )
    if owner_id is not None and owner_id != person_user_id:
        for member_id in own_records:
            await _turn_reminders_on(session, owner_id, member_id)
    # Nobody answers there any more, so nobody should be alarmed either.
    await session.execute(
        update(FamilyMember)
        .where(FamilyMember.family_id == family_id, FamilyMember.linked_user_id == person_user_id)
        .values(linked_user_id=None, alert_user_id=None, alert_after_minutes=None, alert_from=None)
    )
    # The alert itself stays on and goes to the owner instead.
    await session.execute(
        update(FamilyMember)
        .where(FamilyMember.family_id == family_id, FamilyMember.alert_user_id == person_user_id)
        .values(alert_user_id=None)
    )
    await session.execute(
        delete(NotificationPreference).where(
            NotificationPreference.user_id == person_user_id,
            NotificationPreference.family_member_id.in_(members),
        )
    )
    await session.execute(
        delete(CareEvent).where(
            CareEvent.family_id == family_id, CareEvent.recipient_user_id == person_user_id
        )
    )
    left_by_themselves = ended_by == person_user_id
    recipient = owner_id if left_by_themselves else person_user_id
    if recipient is not None:
        session.add(
            CareEvent(
                kind=PERSON_LEFT if left_by_themselves else REMOVED,
                recipient_user_id=recipient,
                family_id=family_id,
                actor_user_id=ended_by,
            )
        )


async def _turn_reminders_on(session: AsyncSession, user_id: UUID, member_id: UUID) -> None:
    preference = await session.scalar(
        select(NotificationPreference).where(
            NotificationPreference.user_id == user_id,
            NotificationPreference.family_member_id == member_id,
        )
    )
    if preference is None:
        session.add(
            NotificationPreference(user_id=user_id, family_member_id=member_id, enabled=True)
        )
    else:
        preference.enabled = True


async def hand_over(
    session: AsyncSession, user_id: UUID, family_id: UUID, new_owner_id: UUID
) -> None:
    await _lock_family(session, family_id)
    await _require_owner(session, user_id, family_id)
    if new_owner_id == user_id:
        return
    if await _role(session, new_owner_id, family_id) is None:
        raise ApiError(404, "PERSON_NOT_FOUND", "This person is not in the family.")
    for person, role in ((user_id, CAREGIVER), (new_owner_id, OWNER)):
        await session.execute(
            update(FamilyMembership)
            .where(FamilyMembership.family_id == family_id, FamilyMembership.user_id == person)
            .values(role=role)
        )
    await session.execute(
        update(Family).where(Family.id == family_id).values(created_by_user_id=new_owner_id)
    )
    await session.commit()


async def set_alert(
    session: AsyncSession, user_id: UUID, member_id: UUID, payload: AlertUpdate
) -> FamilyMember:
    member = await require_accessible_member(session, user_id, member_id, for_write=True)
    if payload.after_minutes is None:
        member.alert_user_id = member.alert_after_minutes = member.alert_from = None
    else:
        role = await _role(session, payload.user_id, member.family_id)
        if role in (None, SELF) or payload.user_id == member.linked_user_id:
            raise ApiError(
                422, "ALERT_PERSON_INVALID", "Choose somebody else who can see these records."
            )
        member.alert_user_id = payload.user_id
        member.alert_after_minutes = payload.after_minutes
        member.alert_from = datetime.now(UTC)
    await session.commit()
    await session.refresh(member)
    return member


async def owner_of(session: AsyncSession, family_id: UUID) -> UUID | None:
    return await session.scalar(
        select(FamilyMembership.user_id).where(
            FamilyMembership.family_id == family_id,
            FamilyMembership.role == OWNER,
            FamilyMembership.status == "active",
        )
    )


async def _people(session: AsyncSession, family_id: UUID) -> list[FamilyPerson]:
    rows = await session.execute(
        select(User.id, User.name, FamilyMembership.role, FamilyMember.id)
        .join(FamilyMembership, FamilyMembership.user_id == User.id)
        .outerjoin(
            FamilyMember,
            (FamilyMember.family_id == family_id) & (FamilyMember.linked_user_id == User.id),
        )
        .where(FamilyMembership.family_id == family_id, FamilyMembership.status == "active")
        .order_by(FamilyMembership.created_at, FamilyMembership.id)
    )
    return [
        FamilyPerson(user_id=user_id, name=name, role=role, family_member_id=member_id)
        for user_id, name, role, member_id in rows
    ]


async def _open_invitations(session: AsyncSession, family_id: UUID) -> list[FamilyInvitation]:
    return list(
        await session.scalars(
            select(FamilyInvitation)
            .where(
                FamilyInvitation.family_id == family_id,
                FamilyInvitation.used_at.is_(None),
                FamilyInvitation.expires_at > datetime.now(UTC),
            )
            .order_by(FamilyInvitation.created_at)
        )
    )


async def _find_invitation(
    session: AsyncSession, user_id: UUID, code: str, *, lock: bool = False
) -> FamilyInvitation:
    guesser = str(user_id)
    wrong_codes.check(guesser)
    statement = select(FamilyInvitation).where(
        FamilyInvitation.code_hash == _fingerprint(code),
        FamilyInvitation.used_at.is_(None),
        FamilyInvitation.expires_at > datetime.now(UTC),
    )
    if lock:
        statement = statement.with_for_update()
    invitation = await session.scalar(statement)
    if invitation is None:
        wrong_codes.failed(guesser)
        raise ApiError(404, "INVITATION_NOT_FOUND", "This code is wrong, used or too old.")
    return invitation


async def _role(session: AsyncSession, user_id: UUID | None, family_id: UUID) -> str | None:
    return await session.scalar(
        select(FamilyMembership.role).where(
            FamilyMembership.family_id == family_id,
            FamilyMembership.user_id == user_id,
            FamilyMembership.status == "active",
        )
    )


async def _require_owner(session: AsyncSession, user_id: UUID, family_id: UUID) -> None:
    if await _role(session, user_id, family_id) != OWNER:
        raise _family_not_found()


async def _lock_family(session: AsyncSession, family_id: UUID) -> None:
    await session.execute(
        select(Family.id).where(Family.id == family_id).with_for_update(key_share=True)
    )


def _fingerprint(code: str) -> str:
    plain = "".join(character for character in code.upper() if character.isalnum())
    return hmac.new(get_settings().jwt_secret.encode(), plain.encode(), hashlib.sha256).hexdigest()


def _family_not_found() -> ApiError:
    return ApiError(404, "FAMILY_NOT_FOUND", "Family was not found.")


def _already_linked() -> ApiError:
    return ApiError(409, "ALREADY_LINKED", "This person already uses their own phone.")
