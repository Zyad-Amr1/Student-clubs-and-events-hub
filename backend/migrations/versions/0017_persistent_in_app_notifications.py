"""Persist account-scoped workflow notifications and membership rejection."""

from alembic import op
import sqlalchemy as sa
from sqlalchemy.dialects import postgresql


revision = "0017_in_app_notifications"
down_revision = "0016_public_club_head_contact"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.drop_constraint(
        "ck_membership_applications_status",
        "membership_applications",
        type_="check",
    )
    op.create_check_constraint(
        "ck_membership_applications_status",
        "membership_applications",
        "status IN ('pending', 'interview_required', 'accepted', 'rejected')",
    )
    op.create_table(
        "in_app_notifications",
        sa.Column(
            "id",
            sa.Uuid(),
            server_default=sa.text("gen_random_uuid()"),
            nullable=False,
        ),
        sa.Column("user_id", sa.Uuid(), nullable=False),
        sa.Column("transition_key", sa.String(length=200), nullable=False),
        sa.Column("kind", sa.String(length=48), nullable=False),
        sa.Column("message", sa.Text(), nullable=False),
        sa.Column("entity_type", sa.String(length=32), nullable=False),
        sa.Column("entity_id", sa.String(length=80), nullable=False),
        sa.Column("target", postgresql.JSONB(astext_type=sa.Text()), nullable=False),
        sa.Column(
            "created_at",
            sa.DateTime(timezone=True),
            server_default=sa.func.now(),
            nullable=False,
        ),
        sa.Column("read_at", sa.DateTime(timezone=True), nullable=True),
        sa.CheckConstraint(
            "length(kind) > 0", name="ck_in_app_notifications_kind"
        ),
        sa.ForeignKeyConstraint(["user_id"], ["users.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
        sa.UniqueConstraint(
            "user_id",
            "transition_key",
            name="uq_in_app_notifications_transition",
        ),
    )
    op.create_index(
        "ix_in_app_notifications_user_unread_created",
        "in_app_notifications",
        ["user_id", "read_at", "created_at"],
    )


def downgrade() -> None:
    op.execute(
        "DO $$ BEGIN "
        "IF EXISTS (SELECT 1 FROM in_app_notifications) THEN "
        "RAISE EXCEPTION 'Refusing to discard persisted notifications'; "
        "END IF; END $$"
    )
    op.execute(
        "DO $$ BEGIN "
        "IF EXISTS (SELECT 1 FROM membership_applications WHERE status='rejected') THEN "
        "RAISE EXCEPTION 'Refusing to discard rejected membership decisions'; "
        "END IF; END $$"
    )
    op.drop_index(
        "ix_in_app_notifications_user_unread_created",
        table_name="in_app_notifications",
    )
    op.drop_table("in_app_notifications")
    op.drop_constraint(
        "ck_membership_applications_status",
        "membership_applications",
        type_="check",
    )
    op.create_check_constraint(
        "ck_membership_applications_status",
        "membership_applications",
        "status IN ('pending', 'interview_required', 'accepted')",
    )
