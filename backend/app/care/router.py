import hashlib
from datetime import UTC, datetime
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, status
from pydantic import BaseModel, Field
from sqlalchemy import func, or_, select, update
from sqlalchemy.ext.asyncio import AsyncSession
from sqlalchemy.orm import aliased

from app.care.models import CareEvent
from app.common.auth import get_current_user
from app.db import get_db_session
from app.doses.models import ScheduledDose
from app.families.access import member_access
from app.families.models import Family, FamilyMember
from app.medications.models import MemberMedication
from app.schedules.models import MedicationSchedule
from app.users.models import User

router = APIRouter(prefix="/care-events", tags=["care"])
DbSession = Annotated[AsyncSession, Depends(get_db_session)]
CurrentUser = Annotated[User, Depends(get_current_user)]


class LateDose(BaseModel):
    id: UUID
    medication_name: str
    strength: str | None
    scheduled_at: datetime
    # As it is now: it may have been answered since the alert.
    status: str


class CareEventResponse(BaseModel):
    id: UUID
    kind: str
    created_at: datetime
    family_id: UUID
    family_name: str
    family_member_id: UUID | None
    family_member_name: str | None
    actor_name: str | None
    doses: list[LateDose]


class Received(BaseModel):
    ids: list[UUID] = Field(max_length=100)


@router.get("", response_model=list[CareEventResponse])
async def waiting_events(
    session: DbSession, current_user: CurrentUser
) -> list[CareEventResponse]:
    """What this person has not heard yet. The phone shows them and then says so below."""
    actor = aliased(User)
    rows = (
        await session.execute(
            select(CareEvent, Family.name, FamilyMember.name, actor.name)
            .join(Family, Family.id == CareEvent.family_id)
            .outerjoin(FamilyMember, FamilyMember.id == CareEvent.family_member_id)
            .outerjoin(actor, actor.id == CareEvent.actor_user_id)
            .where(
                CareEvent.recipient_user_id == current_user.id,
                CareEvent.received_at.is_(None),
                or_(CareEvent.family_member_id.is_(None), member_access(current_user.id)),
            )
            .order_by(CareEvent.created_at, CareEvent.id)
            .limit(100)
        )
    ).all()
    doses: dict[UUID, list[LateDose]] = {event.id: [] for event, *_ in rows}
    for dose, name, strength in await session.execute(
        select(ScheduledDose, MemberMedication.display_name, MemberMedication.strength)
        .join(MemberMedication, MemberMedication.id == ScheduledDose.member_medication_id)
        .where(ScheduledDose.late_event_id.in_(doses))
        .order_by(ScheduledDose.scheduled_at, ScheduledDose.id)
    ):
        doses[dose.late_event_id].append(
            LateDose(
                id=dose.id,
                medication_name=name,
                strength=strength,
                scheduled_at=dose.scheduled_at,
                status=dose.status,
            )
        )
    return [
        CareEventResponse(
            id=event.id,
            kind=event.kind,
            created_at=event.created_at,
            family_id=event.family_id,
            family_name=family_name,
            family_member_id=event.family_member_id,
            family_member_name=member_name,
            actor_name=actor_name,
            doses=doses[event.id],
        )
        for event, family_name, member_name, actor_name in rows
    ]


class PlanStamp(BaseModel):
    stamp: str


@router.get("/plan-stamp", response_model=PlanStamp)
async def plan_stamp(session: DbSession, current_user: CurrentUser) -> PlanStamp:
    """Changes whenever a medicine, routine, answer or person does. A phone asks this often and
    fetches a month of reminders only when it differs."""
    parts: list[str] = []
    for table, member_id in (
        (FamilyMember, FamilyMember.id),
        (MemberMedication, MemberMedication.family_member_id),
        (ScheduledDose, ScheduledDose.family_member_id),
    ):
        query = select(func.count(), func.max(table.updated_at)).select_from(table)
        if table is not FamilyMember:
            query = query.join(FamilyMember, FamilyMember.id == member_id)
        count, latest = (await session.execute(query.where(member_access(current_user.id)))).one()
        parts.append(f"{count}:{latest}")
    count, latest = (
        await session.execute(
            select(func.count(), func.max(MedicationSchedule.updated_at))
            .select_from(MedicationSchedule)
            .join(MemberMedication, MemberMedication.id == MedicationSchedule.member_medication_id)
            .join(FamilyMember, FamilyMember.id == MemberMedication.family_member_id)
            .where(member_access(current_user.id))
        )
    ).one()
    parts.append(f"{count}:{latest}")
    return PlanStamp(stamp=hashlib.sha256("|".join(parts).encode()).hexdigest()[:32])


@router.post("/received", status_code=status.HTTP_204_NO_CONTENT)
async def received(payload: Received, session: DbSession, current_user: CurrentUser) -> None:
    await session.execute(
        update(CareEvent)
        .where(
            CareEvent.id.in_(payload.ids),
            CareEvent.recipient_user_id == current_user.id,
            CareEvent.received_at.is_(None),
        )
        .values(received_at=datetime.now(UTC))
    )
    await session.commit()
