"""Prevent two active interviews from occupying the same day and start time."""

import sqlalchemy as sa
from alembic import op

revision = "0019_interview_slot_unique"
down_revision = "0018_interview_breaks"
branch_labels = None
depends_on = None


def upgrade():
    # Keep every historical row intact. If active duplicate bookings exist,
    # stop before creating the index so they can be reviewed and resolved
    # explicitly instead of silently dropping or moving an appointment.
    op.execute(
        sa.text("""
        DO $$
        BEGIN
            IF EXISTS (
                SELECT 1
                FROM interview_selections
                WHERE released_at IS NULL AND starts_at IS NOT NULL
                GROUP BY day_id, starts_at
                HAVING count(*) > 1
            ) THEN
                RAISE EXCEPTION
                    'Cannot add active interview slot uniqueness: duplicate day/start bookings exist';
            END IF;
        END
        $$;
    """)
    )
    op.create_index(
        "uq_interview_selections_active_day_start",
        "interview_selections",
        ["day_id", "starts_at"],
        unique=True,
        postgresql_where=sa.text("released_at IS NULL AND starts_at IS NOT NULL"),
    )


def downgrade():
    op.drop_index(
        "uq_interview_selections_active_day_start",
        table_name="interview_selections",
    )
