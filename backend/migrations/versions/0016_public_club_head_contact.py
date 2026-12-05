"""Add opt-in public Club Head contact to club profiles."""

from alembic import op
import sqlalchemy as sa


revision = "0016_public_club_head_contact"
down_revision = "0015_event_rejection_reasons"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("clubs", sa.Column("public_head_contact_phone", sa.String(length=32), nullable=True))


def downgrade() -> None:
    op.drop_column("clubs", "public_head_contact_phone")
