from datetime import date, datetime
from decimal import Decimal
from uuid import UUID, uuid4

from sqlalchemy import (
    Boolean,
    CheckConstraint,
    DateTime,
    ForeignKey,
    Index,
    Numeric,
    String,
    Text,
    Uuid,
)
from sqlalchemy.orm import Mapped, mapped_column

from app.db import Base, TimestampMixin


class MedicineMaster(TimestampMixin, Base):
    __tablename__ = "medicine_master"
    __table_args__ = (
        Index(
            "ix_medicine_master_search_trgm",
            "normalized_search_text",
            postgresql_using="gin",
            postgresql_ops={"normalized_search_text": "gin_trgm_ops"},
        ),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    brand_name: Mapped[str | None] = mapped_column(String(160), nullable=True)
    generic_name: Mapped[str] = mapped_column(String(160), nullable=False)
    strength: Mapped[str | None] = mapped_column(String(80), nullable=True)
    dosage_form: Mapped[str | None] = mapped_column(String(80), nullable=True)
    manufacturer: Mapped[str | None] = mapped_column(String(160), nullable=True)
    country: Mapped[str] = mapped_column(String(2), nullable=False)
    source: Mapped[str] = mapped_column(String(120), nullable=False)
    source_reference: Mapped[str | None] = mapped_column(Text, nullable=True)
    normalized_search_text: Mapped[str] = mapped_column(Text, nullable=False)
    active: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)


class MemberMedication(TimestampMixin, Base):
    __tablename__ = "member_medications"
    __table_args__ = (
        Index("ix_member_medications_member_status", "family_member_id", "status"),
        CheckConstraint(
            "(stock_quantity IS NULL AND stock_unit IS NULL AND stock_counted_at IS NULL)"
            " OR (stock_quantity IS NOT NULL AND stock_quantity >= 0"
            " AND stock_unit IS NOT NULL AND stock_counted_at IS NOT NULL)",
            name="ck_member_medication_stock",
        ),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    family_member_id: Mapped[UUID] = mapped_column(
        Uuid, ForeignKey("family_members.id"), nullable=False
    )
    medicine_master_id: Mapped[UUID | None] = mapped_column(
        Uuid, ForeignKey("medicine_master.id"), nullable=True
    )
    prescription_id: Mapped[UUID | None] = mapped_column(
        Uuid, ForeignKey("prescriptions.id", ondelete="SET NULL"), nullable=True
    )
    extraction_id: Mapped[UUID | None] = mapped_column(
        Uuid, ForeignKey("prescription_extractions.id", ondelete="SET NULL"), nullable=True
    )
    # Instruction text as read from a prescription (e.g. "1+0+1"); informational only.
    raw_instruction: Mapped[str | None] = mapped_column(Text, nullable=True)
    meal_relation: Mapped[str | None] = mapped_column(String(32), nullable=True)
    display_name: Mapped[str] = mapped_column(String(180), nullable=False)
    strength: Mapped[str | None] = mapped_column(String(80), nullable=True)
    dosage_form: Mapped[str | None] = mapped_column(String(80), nullable=True)
    status: Mapped[str] = mapped_column(String(20), nullable=False, default="draft")
    start_date: Mapped[date] = mapped_column(nullable=False)
    end_date: Mapped[date | None] = mapped_column(nullable=True)
    created_by_user_id: Mapped[UUID | None] = mapped_column(
        Uuid, ForeignKey("users.id"), nullable=True
    )
    # The last count somebody made. What is left now is worked out from the doses since
    # then (stock.py), so a late or corrected answer can never leave it wrong.
    stock_quantity: Mapped[Decimal | None] = mapped_column(Numeric(10, 3), nullable=True)
    stock_unit: Mapped[str | None] = mapped_column(String(40), nullable=True)
    stock_counted_at: Mapped[datetime | None] = mapped_column(
        DateTime(timezone=True), nullable=True
    )
