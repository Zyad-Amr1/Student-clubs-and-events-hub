"""Add configurable separation between interview appointments."""
from alembic import op
import sqlalchemy as sa

revision = "0018_interview_breaks"
down_revision = "0017_in_app_notifications"
branch_labels = None
depends_on = None


def upgrade():
    # Legacy days keep zero gap so confirmed and historical schedules retain
    # their original configuration. New API-created days default to five.
    op.add_column(
        "interview_days",
        sa.Column("break_minutes", sa.Integer(), server_default=sa.text("0"), nullable=False),
    )
    op.create_check_constraint(
        "ck_interview_days_break_minutes",
        "interview_days",
        "break_minutes BETWEEN 0 AND 120",
    )


def downgrade():
    op.drop_constraint("ck_interview_days_break_minutes", "interview_days", type_="check")
    op.drop_column("interview_days", "break_minutes")
