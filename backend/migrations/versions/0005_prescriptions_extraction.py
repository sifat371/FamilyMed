"""Prescription capture, on-device and cloud extraction, medicine matching.

Revision ID: 0005
Revises: 0004
"""

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op
from sqlalchemy.dialects import postgresql

revision: str = "0005"
down_revision: str | None = "0004"
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    # pg_trgm is a trusted extension on PostgreSQL 13+, so the database owner can create it.
    op.execute("CREATE EXTENSION IF NOT EXISTS pg_trgm")
    op.create_index(
        "ix_medicine_master_search_trgm",
        "medicine_master",
        ["normalized_search_text"],
        postgresql_using="gin",
        postgresql_ops={"normalized_search_text": "gin_trgm_ops"},
    )

    op.create_table(
        "prescriptions",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("family_member_id", sa.Uuid(), nullable=False),
        sa.Column("created_by_user_id", sa.Uuid(), nullable=False),
        sa.Column("status", sa.String(length=20), nullable=False),
        sa.Column("prescription_date", sa.Date(), nullable=True),
        sa.Column("doctor_name", sa.String(length=160), nullable=True),
        sa.Column("facility_name", sa.String(length=160), nullable=True),
        sa.Column("engine", sa.String(length=20), nullable=True),
        sa.Column("image_storage", sa.String(length=20), nullable=False),
        sa.Column("image_content_type", sa.String(length=40), nullable=False),
        sa.Column("image_bytes", sa.Integer(), nullable=False),
        sa.Column("cloud_consent_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column("processing_token", sa.Uuid(), nullable=True),
        sa.Column("processing_started_at", sa.DateTime(timezone=True), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(["family_member_id"], ["family_members.id"]),
        sa.ForeignKeyConstraint(["created_by_user_id"], ["users.id"]),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_prescriptions_member_created",
        "prescriptions",
        ["family_member_id", "created_at"],
    )

    op.create_table(
        "prescription_extractions",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("prescription_id", sa.Uuid(), nullable=False),
        sa.Column("position", sa.Integer(), nullable=False),
        sa.Column("raw_text", sa.Text(), nullable=False),
        sa.Column("confidence", sa.String(length=20), nullable=False),
        sa.Column("status", sa.String(length=20), nullable=False),
        sa.Column("read_name", sa.String(length=180), nullable=True),
        sa.Column("read_strength", sa.String(length=80), nullable=True),
        sa.Column("read_form", sa.String(length=80), nullable=True),
        sa.Column("raw_instruction", sa.Text(), nullable=True),
        sa.Column("meal_relation", sa.String(length=32), nullable=False),
        sa.Column("duration_days", sa.Integer(), nullable=True),
        sa.Column("engine", sa.String(length=20), nullable=False),
        sa.Column("selected_candidate_id", sa.Uuid(), nullable=True),
        sa.Column("member_medication_id", sa.Uuid(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.Column(
            "updated_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["prescription_id"], ["prescriptions.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["member_medication_id"], ["member_medications.id"], ondelete="SET NULL"
        ),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_prescription_extractions_prescription",
        "prescription_extractions",
        ["prescription_id"],
    )

    op.create_table(
        "extraction_candidates",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("extraction_id", sa.Uuid(), nullable=False),
        sa.Column("rank", sa.Integer(), nullable=False),
        sa.Column("medicine_master_id", sa.Uuid(), nullable=True),
        sa.Column("name", sa.String(length=180), nullable=False),
        sa.Column("strength", sa.String(length=80), nullable=True),
        sa.Column("dosage_form", sa.String(length=80), nullable=True),
        sa.Column("generic_name", sa.String(length=160), nullable=True),
        sa.Column("score", sa.Float(), nullable=False),
        sa.ForeignKeyConstraint(
            ["extraction_id"], ["prescription_extractions.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(
            ["medicine_master_id"], ["medicine_master.id"], ondelete="SET NULL"
        ),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_extraction_candidates_extraction",
        "extraction_candidates",
        ["extraction_id"],
    )

    op.create_table(
        "prescription_images",
        sa.Column("prescription_id", sa.Uuid(), nullable=False),
        sa.Column("content", postgresql.BYTEA(), nullable=False),
        sa.Column("content_type", sa.String(length=40), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(
            ["prescription_id"], ["prescriptions.id"], ondelete="CASCADE"
        ),
        sa.PrimaryKeyConstraint("prescription_id"),
    )

    op.create_table(
        "cloud_extraction_usage",
        sa.Column("id", sa.Uuid(), nullable=False),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("prescription_id", sa.Uuid(), nullable=True),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.text("now()"),
            nullable=False,
        ),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"]),
        sa.ForeignKeyConstraint(
            ["prescription_id"], ["prescriptions.id"], ondelete="SET NULL"
        ),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        "ix_cloud_extraction_usage_user_created",
        "cloud_extraction_usage",
        ["user_id", "created_at"],
    )

    op.add_column(
        "member_medications",
        sa.Column("raw_instruction", sa.Text(), nullable=True),
    )
    op.add_column(
        "member_medications",
        sa.Column("meal_relation", sa.String(length=32), nullable=True),
    )
    # Existing columns were plain UUIDs with no values yet; constrain them now.
    op.create_foreign_key(
        "fk_member_medications_prescription",
        "member_medications",
        "prescriptions",
        ["prescription_id"],
        ["id"],
        ondelete="SET NULL",
    )
    op.create_foreign_key(
        "fk_member_medications_extraction",
        "member_medications",
        "prescription_extractions",
        ["extraction_id"],
        ["id"],
        ondelete="SET NULL",
    )


def downgrade() -> None:
    op.drop_constraint(
        "fk_member_medications_extraction", "member_medications", type_="foreignkey"
    )
    op.drop_constraint(
        "fk_member_medications_prescription", "member_medications", type_="foreignkey"
    )
    op.drop_column("member_medications", "meal_relation")
    op.drop_column("member_medications", "raw_instruction")

    op.drop_index("ix_cloud_extraction_usage_user_created", table_name="cloud_extraction_usage")
    op.drop_table("cloud_extraction_usage")
    op.drop_table("prescription_images")
    op.drop_index("ix_extraction_candidates_extraction", table_name="extraction_candidates")
    op.drop_table("extraction_candidates")
    op.drop_index(
        "ix_prescription_extractions_prescription", table_name="prescription_extractions"
    )
    op.drop_table("prescription_extractions")
    op.drop_index("ix_prescriptions_member_created", table_name="prescriptions")
    op.drop_table("prescriptions")
    op.drop_index("ix_medicine_master_search_trgm", table_name="medicine_master")
    # The pg_trgm extension is intentionally left installed: other objects may use it
    # and dropping an extension is not a safe reversal of this migration.
