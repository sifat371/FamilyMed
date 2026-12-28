from datetime import date, datetime
from typing import Annotated, Literal
from uuid import UUID
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

from pydantic import (
    BaseModel,
    ConfigDict,
    Field,
    StringConstraints,
    field_validator,
    model_validator,
)

Name = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=120)]
Relationship = Annotated[
    str,
    StringConstraints(strip_whitespace=True, min_length=1, max_length=40),
]


def _validate_timezone(value: str) -> str:
    try:
        ZoneInfo(value)
    except ZoneInfoNotFoundError as exc:
        raise ValueError("invalid IANA timezone") from exc
    return value


def _validate_dob(value: date | None) -> date | None:
    if value is not None and value > date.today():
        raise ValueError("date of birth cannot be in the future")
    return value


class FamilyMemberCreate(BaseModel):
    name: Name
    relationship: Relationship
    date_of_birth: date | None = None
    preferred_language: Literal["en", "bn"]
    timezone: str

    _dob = field_validator("date_of_birth")(_validate_dob)
    _timezone = field_validator("timezone")(_validate_timezone)


class FamilyMemberUpdate(BaseModel):
    name: Name | None = None
    relationship: Relationship | None = None
    date_of_birth: date | None = None
    preferred_language: Literal["en", "bn"] | None = None
    timezone: str | None = None

    @field_validator("date_of_birth")
    @classmethod
    def validate_dob(cls, value: date | None) -> date | None:
        return _validate_dob(value)

    @field_validator("timezone")
    @classmethod
    def validate_timezone(cls, value: str | None) -> str | None:
        return None if value is None else _validate_timezone(value)

    @model_validator(mode="after")
    def reject_null_required_fields(self) -> "FamilyMemberUpdate":
        for field_name in ("name", "relationship", "preferred_language", "timezone"):
            if field_name in self.model_fields_set and getattr(self, field_name) is None:
                raise ValueError(f"{field_name} cannot be null")
        return self


class FamilyMemberResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    name: str
    relationship: str
    date_of_birth: date | None
    preferred_language: str
    timezone: str
    family_id: UUID
    linked_user_id: UUID | None
    alert_user_id: UUID | None
    alert_after_minutes: int | None


class AlertUpdate(BaseModel):
    """Who hears about a dose that is not marked. No minutes switches it off."""

    model_config = ConfigDict(extra="forbid")

    user_id: UUID | None = None
    after_minutes: int | None = Field(default=None, ge=15, le=720)

    @model_validator(mode="after")
    def someone_must_hear_it(self) -> "AlertUpdate":
        if self.after_minutes is not None and self.user_id is None:
            raise ValueError("choose who gets the alert")
        return self


class InvitationCreate(BaseModel):
    model_config = ConfigDict(extra="forbid")

    role: Literal["caregiver", "viewer", "self"]
    family_member_id: UUID | None = None

    @model_validator(mode="after")
    def own_phone_needs_a_person(self) -> "InvitationCreate":
        if (self.role == "self") != (self.family_member_id is not None):
            raise ValueError("family_member_id belongs to the role 'self', and only there")
        return self


class InvitationCode(BaseModel):
    code: Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=32)]


class InvitationResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    role: str
    family_member_id: UUID | None
    expires_at: datetime


class InvitationCreated(InvitationResponse):
    # Shown once. The server keeps only its fingerprint.
    code: str


class InvitationPreview(BaseModel):
    """What somebody sees before saying yes."""

    family_name: str
    invited_by_name: str
    role: str
    # Whose records are shared: one's own, or everybody's in the family.
    people: list[str]
    # Accounts that will be able to see them.
    seen_by: list[str]
    expires_at: datetime


class FamilyPerson(BaseModel):
    user_id: UUID
    name: str
    role: str
    # Set for a person who uses their own phone.
    family_member_id: UUID | None


class FamilyResponse(BaseModel):
    id: UUID
    name: str
    my_role: str
    people: list[FamilyPerson]
    invitations: list[InvitationResponse]


class NewOwner(BaseModel):
    user_id: UUID
