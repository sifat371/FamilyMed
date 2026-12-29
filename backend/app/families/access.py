"""The one rule for who may see or change a person's records."""

from uuid import UUID

from sqlalchemy import ColumnElement, and_, exists, or_

from app.families.models import FamilyMember, FamilyMembership

OWNER = "owner"
CAREGIVER = "caregiver"
VIEWER = "viewer"
SELF = "self"  # the person's own phone: only their own records

CHANGES_EVERYONE = (OWNER, CAREGIVER)
SEES_EVERYONE = (OWNER, CAREGIVER, VIEWER)


def member_access(user_id: UUID, *, for_write: bool = False) -> ColumnElement[bool]:
    """A condition for any query that already includes FamilyMember."""
    return and_(
        FamilyMember.archived_at.is_(None),
        exists().where(
            FamilyMembership.family_id == FamilyMember.family_id,
            FamilyMembership.user_id == user_id,
            FamilyMembership.status == "active",
            or_(
                FamilyMembership.role.in_(CHANGES_EVERYONE if for_write else SEES_EVERYONE),
                and_(
                    FamilyMembership.role == SELF,
                    FamilyMember.linked_user_id == user_id,
                ),
            ),
        ),
    )
