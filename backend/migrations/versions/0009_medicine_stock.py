"""How much of a medicine is at home, as somebody counted it.

Revision ID: 0009
Revises: 0008
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = "0009"
down_revision: str | None = "0008"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        "member_medications", sa.Column("stock_quantity", sa.Numeric(10, 3), nullable=True)
    )
    op.add_column(
        "member_medications", sa.Column("stock_unit", sa.String(length=40), nullable=True)
    )
    op.add_column(
        "member_medications",
        sa.Column("stock_counted_at", sa.DateTime(timezone=True), nullable=True),
    )
    op.create_check_constraint(
        "ck_member_medication_stock",
        "member_medications",
        "(stock_quantity IS NULL AND stock_unit IS NULL AND stock_counted_at IS NULL)"
        " OR (stock_quantity IS NOT NULL AND stock_quantity >= 0"
        " AND stock_unit IS NOT NULL AND stock_counted_at IS NOT NULL)",
    )


def downgrade() -> None:
    op.drop_constraint("ck_member_medication_stock", "member_medications", type_="check")
    op.drop_column("member_medications", "stock_counted_at")
    op.drop_column("member_medications", "stock_unit")
    op.drop_column("member_medications", "stock_quantity")
