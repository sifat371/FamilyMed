from datetime import date, datetime
from uuid import UUID, uuid4

from sqlalchemy import (
    Date,
    DateTime,
    Float,
    ForeignKey,
    Index,
    Integer,
    LargeBinary,
    String,
    Text,
    Uuid,
    func,
)
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.db import Base, TimestampMixin


class Prescription(TimestampMixin, Base):
    __tablename__ = "prescriptions"
    __table_args__ = (Index("ix_prescriptions_member_created", "family_member_id", "created_at"),)

    # The client-supplied creation_id becomes the primary key (retry-safe uploads).
    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    family_member_id: Mapped[UUID] = mapped_column(
        Uuid, ForeignKey("family_members.id"), nullable=False
    )
    created_by_user_id: Mapped[UUID | None] = mapped_column(
        Uuid, ForeignKey("users.id"), nullable=True
    )
    # uploaded | processing | needs_review | verified | failed
    status: Mapped[str] = mapped_column(String(20), nullable=False, default="uploaded")
    prescription_date: Mapped[date | None] = mapped_column(Date, nullable=True)
    doctor_name: Mapped[str | None] = mapped_column(String(160), nullable=True)
    facility_name: Mapped[str | None] = mapped_column(String(160), nullable=True)
    engine: Mapped[str | None] = mapped_column(String(20), nullable=True)
    image_storage: Mapped[str] = mapped_column(String(20), nullable=False)
    image_content_type: Mapped[str] = mapped_column(String(40), nullable=False)
    image_bytes: Mapped[int] = mapped_column(Integer, nullable=False)
    cloud_consent_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
    # A cloud run marks the prescription as processing with a token; a crash leaves
    # the token behind and it is reclaimed once it is older than the stale window.
    processing_token: Mapped[UUID | None] = mapped_column(Uuid, nullable=True)
    processing_started_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )


class PrescriptionExtraction(TimestampMixin, Base):
    __tablename__ = "prescription_extractions"
    __table_args__ = (Index("ix_prescription_extractions_prescription", "prescription_id"),)

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    prescription_id: Mapped[UUID] = mapped_column(
        Uuid, ForeignKey("prescriptions.id", ondelete="CASCADE"), nullable=False
    )
    position: Mapped[int] = mapped_column(Integer, nullable=False)
    raw_text: Mapped[str] = mapped_column(Text, nullable=False, default="")
    # likely | unsure | unreadable
    confidence: Mapped[str] = mapped_column(String(20), nullable=False)
    # suggested | selected | confirmed | corrected | rejected
    status: Mapped[str] = mapped_column(String(20), nullable=False, default="suggested")
    read_name: Mapped[str | None] = mapped_column(String(180), nullable=True)
    read_strength: Mapped[str | None] = mapped_column(String(80), nullable=True)
    read_form: Mapped[str | None] = mapped_column(String(80), nullable=True)
    raw_instruction: Mapped[str | None] = mapped_column(Text, nullable=True)
    meal_relation: Mapped[str] = mapped_column(String(32), nullable=False, default="unspecified")
    duration_days: Mapped[int | None] = mapped_column(Integer, nullable=True)
    engine: Mapped[str] = mapped_column(String(20), nullable=False)
    selected_candidate_id: Mapped[UUID | None] = mapped_column(Uuid, nullable=True)
    member_medication_id: Mapped[UUID | None] = mapped_column(
        Uuid, ForeignKey("member_medications.id", ondelete="SET NULL"), nullable=True
    )
    candidates: Mapped[list["ExtractionCandidate"]] = relationship(
        order_by="ExtractionCandidate.rank",
        passive_deletes=True,
        viewonly=False,
    )


class ExtractionCandidate(Base):
    __tablename__ = "extraction_candidates"
    __table_args__ = (Index("ix_extraction_candidates_extraction", "extraction_id"),)

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    extraction_id: Mapped[UUID] = mapped_column(
        Uuid, ForeignKey("prescription_extractions.id", ondelete="CASCADE"), nullable=False
    )
    rank: Mapped[int] = mapped_column(Integer, nullable=False)
    medicine_master_id: Mapped[UUID | None] = mapped_column(
        Uuid, ForeignKey("medicine_master.id", ondelete="SET NULL"), nullable=True
    )
    name: Mapped[str] = mapped_column(String(180), nullable=False)
    strength: Mapped[str | None] = mapped_column(String(80), nullable=True)
    dosage_form: Mapped[str | None] = mapped_column(String(80), nullable=True)
    generic_name: Mapped[str | None] = mapped_column(String(160), nullable=True)
    score: Mapped[float] = mapped_column(Float, nullable=False)


class PrescriptionImage(Base):
    """Image bytes, used only when FAMILYMED_PRESCRIPTION_STORAGE=database."""

    __tablename__ = "prescription_images"

    prescription_id: Mapped[UUID] = mapped_column(
        Uuid, ForeignKey("prescriptions.id", ondelete="CASCADE"), primary_key=True
    )
    content: Mapped[bytes] = mapped_column(LargeBinary, nullable=False)
    content_type: Mapped[str] = mapped_column(String(40), nullable=False)
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )


class CloudExtractionUsage(Base):
    """One row per cloud extraction attempt; counted per user per UTC day."""

    __tablename__ = "cloud_extraction_usage"
    __table_args__ = (Index("ix_cloud_extraction_usage_user_created", "user_id", "created_at"),)

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    user_id: Mapped[UUID] = mapped_column(Uuid, ForeignKey("users.id"), nullable=False)
    prescription_id: Mapped[UUID | None] = mapped_column(
        Uuid, ForeignKey("prescriptions.id", ondelete="SET NULL"), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), nullable=False, server_default=func.now()
    )
