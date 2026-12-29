"""Tells one person, once, about a dose that is not marked.

"Not marked" is all we know: the medicine may have been taken without a tap, or the phone
may be offline. No text may call it missed.
"""

from collections import defaultdict
from datetime import UTC, datetime, timedelta
from uuid import UUID

from sqlalchemy import func, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.care.models import DOSE_NOT_MARKED, CareEvent
from app.doses.models import ScheduledDose
from app.families.access import SEES_EVERYONE
from app.families.models import FamilyMember, FamilyMembership
from app.families.sharing import owner_of
from app.medications.models import MemberMedication
from app.schedules.models import MedicationSchedule

# After a long stop of the server, old doses are history and not news.
TOO_OLD = timedelta(hours=12)


async def raise_alerts(session: AsyncSession, now_utc: datetime) -> int:
    """Saves the alerts that are due and returns how many. Doses that are due together
    become one alert. Safe to run in two places at once."""
    now_utc = now_utc.astimezone(UTC)
    # GREATEST ignores an empty snooze.
    due_at = func.greatest(ScheduledDose.scheduled_at, ScheduledDose.snoozed_until)
    report_at = due_at + func.make_interval(0, 0, 0, 0, 0, FamilyMember.alert_after_minutes)
    rows = (
        await session.execute(
            select(ScheduledDose.id, FamilyMember)
            .join(FamilyMember, FamilyMember.id == ScheduledDose.family_member_id)
            .join(MemberMedication, MemberMedication.id == ScheduledDose.member_medication_id)
            .join(MedicationSchedule, MedicationSchedule.id == ScheduledDose.schedule_id)
            .where(
                ScheduledDose.status.in_(["upcoming", "pending"]),
                ScheduledDose.late_event_id.is_(None),
                ScheduledDose.scheduled_at > now_utc - timedelta(days=2),
                MemberMedication.status == "active",
                MedicationSchedule.status == "active",
                FamilyMember.archived_at.is_(None),
                FamilyMember.alert_after_minutes.is_not(None),
                due_at >= FamilyMember.alert_from,
                report_at <= now_utc,
                report_at > now_utc - TOO_OLD,
            )
            .order_by(ScheduledDose.id)
            # A dose that somebody is answering right now is left for the next round.
            .with_for_update(of=ScheduledDose, skip_locked=True, key_share=True)
        )
    ).all()

    late: dict[UUID, list[UUID]] = defaultdict(list)
    members: dict[UUID, FamilyMember] = {}
    for dose_id, member in rows:
        late[member.id].append(dose_id)
        members[member.id] = member

    raised = 0
    for member_id, dose_ids in late.items():
        recipient = await _recipient(session, members[member_id])
        if recipient is None:
            continue
        event = CareEvent(
            kind=DOSE_NOT_MARKED,
            recipient_user_id=recipient,
            family_id=members[member_id].family_id,
            family_member_id=member_id,
            created_at=now_utc,
        )
        session.add(event)
        await session.flush()
        await session.execute(
            update(ScheduledDose)
            .where(ScheduledDose.id.in_(dose_ids))
            .values(late_event_id=event.id)
        )
        raised += 1
    await session.commit()
    return raised


async def _recipient(session: AsyncSession, member: FamilyMember) -> UUID | None:
    """The chosen person while they can still see the records, else the owner. Never the
    person whose dose it is."""
    if member.alert_user_id is not None and member.alert_user_id != member.linked_user_id:
        chosen = await session.scalar(
            select(FamilyMembership.user_id).where(
                FamilyMembership.family_id == member.family_id,
                FamilyMembership.user_id == member.alert_user_id,
                FamilyMembership.status == "active",
                FamilyMembership.role.in_(SEES_EVERYONE),
            )
        )
        if chosen is not None:
            return chosen
    owner_id = await owner_of(session, member.family_id)
    return None if owner_id == member.linked_user_id else owner_id
