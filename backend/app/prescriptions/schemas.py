from datetime import date, datetime
from typing import Annotated, Literal
from uuid import UUID

from pydantic import BaseModel, ConfigDict, Field, StringConstraints, model_validator

from app.medications.schemas import MemberMedicationResponse

Confidence = Literal["likely", "unsure", "unreadable"]
ExtractionStatus = Literal["suggested", "selected", "confirmed", "corrected", "rejected"]
PrescriptionStatus = Literal[
    "uploaded", "queued", "processing", "needs_review", "verified", "failed"
]
MealRelation = Literal["before_food", "after_food", "with_food", "unspecified"]
EngineName = Literal["on_device", "cloud"]

DisplayName = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1, max_length=180)]
OptionalText = Annotated[str | None, StringConstraints(strip_whitespace=True, max_length=80)]


class CapabilitiesResponse(BaseModel):
    cloud_extraction: bool


class PrescriptionResponse(BaseModel):
    id: UUID
    family_member_id: UUID
    status: PrescriptionStatus
    prescription_date: date | None
    doctor_name: str | None
    facility_name: str | None
    engine: EngineName | None
    created_at: datetime
    medicine_count: int


class CandidateResponse(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: UUID
    rank: int
    name: str
    strength: str | None
    dosage_form: str | None
    generic_name: str | None
    medicine_master_id: UUID | None
    score: float


class ExtractionResponse(BaseModel):
    id: UUID
    prescription_id: UUID
    position: int
    raw_text: str
    confidence: Confidence
    status: ExtractionStatus
    read_name: str | None
    read_strength: str | None
    read_form: str | None
    raw_instruction: str | None
    meal_relation: MealRelation
    duration_days: int | None
    selected_candidate_id: UUID | None
    member_medication_id: UUID | None
    candidates: list[CandidateResponse]


class WaitingPrescription(BaseModel):
    id: UUID
    family_member_id: UUID
    family_member_name: str
    status: PrescriptionStatus


class PrescriptionDetailResponse(PrescriptionResponse):
    # While it stands in line: how many photos come first.
    ahead: int | None = None
    extractions: list[ExtractionResponse]


class ExtractRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    engine: EngineName
    ocr_text: str | None = Field(default=None, max_length=20000)
    cloud_consent: bool = False
    # False puts the photo in line and answers at once. Older apps wait for the result.
    wait: bool = True


class SelectCandidateRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    candidate_id: UUID | None = None


class ConfirmExtractionRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    creation_id: UUID
    display_name: DisplayName
    strength: OptionalText = None
    dosage_form: OptionalText = None
    start_date: date
    end_date: date | None = None

    @model_validator(mode="after")
    def validate_dates(self) -> "ConfirmExtractionRequest":
        if self.end_date is not None and self.end_date < self.start_date:
            raise ValueError("end date cannot be before start date")
        return self


class ConfirmExtractionResponse(BaseModel):
    extraction: ExtractionResponse
    medication: MemberMedicationResponse
