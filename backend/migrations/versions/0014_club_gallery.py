"""Store up to six independently managed photos per club."""

from alembic import op
import sqlalchemy as sa

revision = "0014_club_gallery"
down_revision = "0013_club_head_requests"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "club_gallery_images",
        sa.Column("id", sa.Uuid(), primary_key=True, server_default=sa.text("gen_random_uuid()")),
        sa.Column(
            "club_id",
            sa.Uuid(),
            sa.ForeignKey("clubs.id", name="fk_club_gallery_club_id", ondelete="CASCADE"),
            nullable=False,
        ),
        sa.Column("position", sa.SmallInteger(), nullable=False),
        sa.Column("image_url", sa.Text(), nullable=False),
        sa.CheckConstraint("position BETWEEN 1 AND 6", name="ck_club_gallery_position"),
        sa.UniqueConstraint("club_id", "position", name="uq_club_gallery_position"),
    )


def downgrade() -> None:
    op.drop_table("club_gallery_images")
