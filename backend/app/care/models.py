from datetime import UTC, datetime
from uuid import UUID, uuid4

from sqlalchemy import CheckConstraint, DateTime, ForeignKey, Index, String, Uuid, func, text
from sqlalchemy.orm import Mapped, mapped_column

from app.db import Base

DOSE_NOT_MARKED = "dose_not_marked"
PERSON_JOINED = "person_joined"
PERSON_LEFT = "person_left"
REMOVED = "removed"


class CareEvent(Base):
    """Something one person must hear about, saved together with what caused it."""

    __tablename__ = "care_events"
    __table_args__ = (
        CheckConstraint(
            "kind IN ('dose_not_marked','person_joined','person_left','removed')",
            name="ck_care_event_kind",
        ),
        Index(
            "ix_care_events_waiting",
            "recipient_user_id",
            "created_at",
            postgresql_where=text("received_at IS NULL"),
        ),
    )

    id: Mapped[UUID] = mapped_column(Uuid, primary_key=True, default=uuid4)
    kind: Mapped[str] = mapped_column(String(32), nullable=False)
    recipient_user_id: Mapped[UUID] = mapped_column(
        Uuid, ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    family_id: Mapped[UUID] = mapped_column(
        Uuid, ForeignKey("families.id", ondelete="CASCADE"), nullable=False
    )
    family_member_id: Mapped[UUID | None] = mapped_column(
        Uuid, ForeignKey("family_members.id", ondelete="CASCADE"), nullable=True
    )
    actor_user_id: Mapped[UUID | None] = mapped_column(
        Uuid, ForeignKey("users.id", ondelete="SET NULL"), nullable=True
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True),
        nullable=False,
        default=lambda: datetime.now(UTC),
        server_default=func.now(),
    )
    # When the recipient's phone said that it has it.
    received_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
