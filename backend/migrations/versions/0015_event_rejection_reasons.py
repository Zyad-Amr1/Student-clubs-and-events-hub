"""Persist a Student Affairs reason for rejected event submissions."""

from alembic import op
import sqlalchemy as sa


revision = "0015_event_rejection_reasons"
down_revision = "0014_club_gallery"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("events", sa.Column("rejection_reason", sa.Text(), nullable=True))


def downgrade() -> None:
    op.drop_column("events", "rejection_reason")
