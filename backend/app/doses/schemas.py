from datetime import date, datetime, time
from decimal import Decimal
from typing import Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, model_validator


class DoseActionRequest(BaseModel):
    client_action_id: UUID
    occurred_at: datetime


class SnoozeRequest(DoseActionRequest):
    snoozed_until: datetime

    @model_validator(mode="after")
    def validate_snooze_time(self) -> "SnoozeRequest":
        if self.snoozed_until <= self.occurred_at:
            raise ValueError("snoozed_until must be later than occurred_at")
        return self


class CorrectionRequest(DoseActionRequest):
    # "pending" undoes an answer given by mistake.
    new_status: Literal["pending", "taken", "skipped", "missed"]
    effective_at: datetime
    reason: str | None = Field(default=None, max_length=500)

    @model_validator(mode="after")
    def validate_effective_time(self) -> "CorrectionRequest":
        if self.effective_at > self.occurred_at:
            raise ValueError("effective_at cannot be later than occurred_at")
        return self


class DoseProjection(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    schedule_id: UUID
    family_member_id: UUID
    member_medication_id: UUID
    scheduled_at: datetime
    scheduled_local_date: date
    scheduled_local_time: time
    timezone: str
    quantity: Decimal
    unit: str
    meal_relation: str | None
    status: str
    snoozed_until: datetime | None
    taken_at: datetime | None
    skipped_at: datetime | None
    missed_at: datetime | None


class TodayDoseResponse(DoseProjection):
    family_member_name: str
    medication_name: str
    strength: str | None
    effective_reminder_at: datetime
    # Who gave the answer. Empty when the app closed the dose, or when that account is gone.
    answered_by_user_id: UUID | None = None
    answered_by_name: str | None = None


class TodayMemberResponse(BaseModel):
    member_id: UUID
    member_name: str
    relationship: str
    local_date: date
    timezone: str
    # owner | caregiver | viewer | self, so that a phone offers only what it may change.
    my_role: str
    # Somebody else answers on their own phone, so nobody needs to be asked here on time.
    has_own_phone: bool
    taken_count: int
    total_count: int
    doses: list[TodayDoseResponse]


class DoseEventResponse(BaseModel):
    action: str
    occurred_at: datetime
    recorded_at: datetime
    # Who answered. Empty when the app did it, or when that account is gone.
    performed_by_name: str | None = None
    metadata: dict[str, object]


class HistoryDoseResponse(TodayDoseResponse):
    events: list[DoseEventResponse]


class HistoryDayResponse(BaseModel):
    local_date: date
    doses: list[HistoryDoseResponse]


class MemberHistoryResponse(BaseModel):
    member_id: UUID
    member_name: str
    timezone: str
    from_date: date
    to_date: date
    marked_adherence_percentage: Decimal | None
    days: list[HistoryDayResponse]
