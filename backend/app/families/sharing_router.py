from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, status
from sqlalchemy.ext.asyncio import AsyncSession

from app.common.auth import get_current_user
from app.db import get_db_session
from app.families import sharing
from app.families.schemas import (
    AlertUpdate,
    FamilyMemberResponse,
    FamilyResponse,
    InvitationCode,
    InvitationCreate,
    InvitationCreated,
    InvitationPreview,
    NewOwner,
)
from app.users.models import User

router = APIRouter(tags=["family"])
DbSession = Annotated[AsyncSession, Depends(get_db_session)]
CurrentUser = Annotated[User, Depends(get_current_user)]


@router.get("/families", response_model=list[FamilyResponse])
async def families(session: DbSession, current_user: CurrentUser) -> list[FamilyResponse]:
    return await sharing.list_families(session, current_user.id)


@router.post(
    "/families/{family_id}/invitations",
    response_model=InvitationCreated,
    status_code=status.HTTP_201_CREATED,
)
async def invite(
    family_id: UUID, payload: InvitationCreate, session: DbSession, current_user: CurrentUser
) -> InvitationCreated:
    return await sharing.create_invitation(session, current_user.id, family_id, payload)


@router.delete(
    "/families/{family_id}/invitations/{invitation_id}", status_code=status.HTTP_204_NO_CONTENT
)
async def cancel(
    family_id: UUID, invitation_id: UUID, session: DbSession, current_user: CurrentUser
) -> None:
    await sharing.cancel_invitation(session, current_user.id, family_id, invitation_id)


@router.delete(
    "/families/{family_id}/people/{person_user_id}", status_code=status.HTTP_204_NO_CONTENT
)
async def remove(
    family_id: UUID, person_user_id: UUID, session: DbSession, current_user: CurrentUser
) -> None:
    await sharing.remove_person(session, current_user.id, family_id, person_user_id)


@router.put("/families/{family_id}/owner", status_code=status.HTTP_204_NO_CONTENT)
async def owner(
    family_id: UUID, payload: NewOwner, session: DbSession, current_user: CurrentUser
) -> None:
    await sharing.hand_over(session, current_user.id, family_id, payload.user_id)


# The code travels in the body, so it never lands in an address log.
@router.post("/family-invitations/preview", response_model=InvitationPreview)
async def preview(
    payload: InvitationCode, session: DbSession, current_user: CurrentUser
) -> InvitationPreview:
    return await sharing.preview_invitation(session, current_user.id, payload.code)


@router.post("/family-invitations/accept", response_model=list[FamilyResponse])
async def accept(
    payload: InvitationCode, session: DbSession, current_user: CurrentUser
) -> list[FamilyResponse]:
    await sharing.accept_invitation(session, current_user.id, payload.code)
    return await sharing.list_families(session, current_user.id)


@router.put("/family-members/{member_id}/alert", response_model=FamilyMemberResponse)
async def alert(
    member_id: UUID, payload: AlertUpdate, session: DbSession, current_user: CurrentUser
) -> FamilyMemberResponse:
    member = await sharing.set_alert(session, current_user.id, member_id, payload)
    return FamilyMemberResponse.model_validate(member)
