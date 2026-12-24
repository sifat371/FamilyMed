"""Weekday and every-N-days schedules, and indexes for the daily refresh.

Revision ID: 0006
Revises: 0005
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0006"
down_revision: str | None = "0005"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    # Every existing routine is daily, which is what the default says.
    op.add_column(
        "medication_schedules",
        sa.Column("repeat_kind", sa.String(length=20), server_default="daily", nullable=False),
    )
    op.add_column(
        "medication_schedules",
        sa.Column("weekday_mask", sa.SmallInteger(), nullable=True),
    )
    op.add_column(
        "medication_schedules",
        sa.Column("interval_days", sa.SmallInteger(), nullable=True),
    )
    op.create_check_constraint(
        "ck_medication_schedule_repeat",
        "medication_schedules",
        "(repeat_kind = 'daily' AND weekday_mask IS NULL AND interval_days IS NULL)"
        " OR (repeat_kind = 'weekdays' AND weekday_mask IS NOT NULL"
        " AND weekday_mask BETWEEN 1 AND 127 AND interval_days IS NULL)"
        " OR (repeat_kind = 'interval' AND interval_days IS NOT NULL"
        " AND interval_days BETWEEN 2 AND 30 AND weekday_mask IS NULL)",
    )
    op.create_index(
        "ix_scheduled_doses_open",
        "scheduled_doses",
        ["schedule_id", "scheduled_at"],
        postgresql_where=sa.text("status IN ('upcoming', 'pending')"),
    )
    op.create_index("ix_dose_logs_scheduled_dose", "dose_logs", ["scheduled_dose_id"])


def downgrade() -> None:
    # A weekly medicine must never turn into a daily one, so the older code may
    # only take over once no such routine is left.
    remaining = op.get_bind().scalar(
        sa.text(
            "SELECT count(*) FROM medication_schedules"
            " WHERE repeat_kind <> 'daily' AND status <> 'ended'"
        )
    )
    if remaining:
        raise RuntimeError("End or change the non-daily routines before downgrading.")
    op.drop_index("ix_dose_logs_scheduled_dose", table_name="dose_logs")
    op.drop_index("ix_scheduled_doses_open", table_name="scheduled_doses")
    op.drop_constraint("ck_medication_schedule_repeat", "medication_schedules", type_="check")
    op.drop_column("medication_schedules", "interval_days")
    op.drop_column("medication_schedules", "weekday_mask")
    op.drop_column("medication_schedules", "repeat_kind")
