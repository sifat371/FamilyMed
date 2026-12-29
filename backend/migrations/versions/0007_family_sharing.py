"""Shared families: roles, invitations, and alerts that are sent once.

Revision ID: 0007
Revises: 0006
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0007"
down_revision: str | None = "0006"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

_CREATED_BY = ("member_medications", "medication_schedules", "prescriptions")


def upgrade() -> None:
    op.create_check_constraint(
        "ck_family_membership_role",
        "family_memberships",
        "role IN ('owner','caregiver','viewer','self')",
    )
    op.add_column("family_members", sa.Column("alert_user_id", sa.Uuid(), nullable=True))
    op.add_column("family_members", sa.Column("alert_after_minutes", sa.Integer(), nullable=True))
    op.add_column(
        "family_members", sa.Column("alert_from", sa.DateTime(timezone=True), nullable=True)
    )
    op.create_foreign_key(
        "fk_family_members_alert_user",
        "family_members",
        "users",
        ["alert_user_id"],
        ["id"],
        ondelete="SET NULL",
    )
    # A helper may delete their account while the family keeps what they wrote down.
    for table in _CREATED_BY:
        op.alter_column(table, "created_by_user_id", existing_type=sa.Uuid(), nullable=True)

    op.create_table(
        "family_invitations",
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column(
            "family_id",
            sa.Uuid(),
            sa.ForeignKey("families.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "created_by_user_id",
            sa.Uuid(),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("role", sa.String(length=20), nullable=False),
        sa.Column(
            "family_member_id",
            sa.Uuid(),
            sa.ForeignKey("family_members.id", ondelete="CASCADE"),
            nullable=True,
        ),
        sa.Column("code_hash", sa.String(length=64), nullable=False, unique=True),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("used_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_index("ix_family_invitations_family_id", "family_invitations", ["family_id"])

    op.create_table(
        "care_events",
        sa.Column("id", sa.Uuid(), primary_key=True),
        sa.Column("kind", sa.String(length=32), nullable=False),
        sa.Column(
            "recipient_user_id",
            sa.Uuid(),
            sa.ForeignKey("users.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "family_id",
            sa.Uuid(),
            sa.ForeignKey("families.id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column(
            "family_member_id",
            sa.Uuid(),
            sa.ForeignKey("family_members.id", ondelete="CASCADE"),
            nullable=True,
        ),
        sa.Column(
            "actor_user_id",
            sa.Uuid(),
            sa.ForeignKey("users.id", ondelete="SET NULL"),
            nullable=True,
        ),
        sa.Column(
            "created_at", sa.DateTime(timezone=True), server_default=sa.func.now(), nullable=False
        ),
        sa.Column("received_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint(
            "kind IN ('dose_not_marked','person_joined','person_left','removed')",
            name="ck_care_event_kind",
        ),
    )
    op.create_index(
        "ix_care_events_waiting",
        "care_events",
        ["recipient_user_id", "created_at"],
        postgresql_where=sa.text("received_at IS NULL"),
    )

    op.add_column("scheduled_doses", sa.Column("late_event_id", sa.Uuid(), nullable=True))
    op.create_foreign_key(
        "fk_scheduled_doses_late_event",
        "scheduled_doses",
        "care_events",
        ["late_event_id"],
        ["id"],
        ondelete="SET NULL",
    )
    op.create_index("ix_scheduled_doses_late_event_id", "scheduled_doses", ["late_event_id"])


def downgrade() -> None:
    # Older code shows a whole family to every role, so it may only take over once
    # nobody is limited to their own records.
    limited = op.get_bind().scalar(
        sa.text("SELECT count(*) FROM family_memberships WHERE role = 'self'")
    )
    if limited:
        raise RuntimeError("Unlink the people who use their own phone before downgrading.")
    op.drop_index("ix_scheduled_doses_late_event_id", table_name="scheduled_doses")
    op.drop_constraint("fk_scheduled_doses_late_event", "scheduled_doses", type_="foreignkey")
    op.drop_column("scheduled_doses", "late_event_id")
    op.drop_table("care_events")
    op.drop_table("family_invitations")
    # The older code needs a creator: the family's own creator takes the place of one
    # who deleted their account.
    for table, member in (
        ("prescriptions", "t.family_member_id"),
        ("member_medications", "t.family_member_id"),
        (
            "medication_schedules",
            "(SELECT family_member_id FROM member_medications WHERE id = t.member_medication_id)",
        ),
    ):
        op.execute(
            f"UPDATE {table} t SET created_by_user_id = f.created_by_user_id"
            f" FROM family_members m JOIN families f ON f.id = m.family_id"
            f" WHERE t.created_by_user_id IS NULL AND m.id = {member}"
        )
        op.alter_column(table, "created_by_user_id", existing_type=sa.Uuid(), nullable=False)
    op.drop_constraint("fk_family_members_alert_user", "family_members", type_="foreignkey")
    op.drop_column("family_members", "alert_from")
    op.drop_column("family_members", "alert_after_minutes")
    op.drop_column("family_members", "alert_user_id")
    op.drop_constraint("ck_family_membership_role", "family_memberships", type_="check")
