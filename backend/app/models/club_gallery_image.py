"""Small, ordered club gallery images stored independently of the club logo."""

from uuid import UUID

from sqlalchemy import CheckConstraint, ForeignKey, SmallInteger, Text, UniqueConstraint, Uuid, text
from sqlalchemy.orm import Mapped, mapped_column

from app.database import Base


GALLERY_LIMIT = 6


class ClubGalleryImage(Base):
    __tablename__ = "club_gallery_images"
    __table_args__ = (
        CheckConstraint(f"position BETWEEN 1 AND {GALLERY_LIMIT}", name="ck_club_gallery_position"),
        UniqueConstraint("club_id", "position", name="uq_club_gallery_position"),
    )

    id: Mapped[UUID] = mapped_column(
        Uuid, primary_key=True, server_default=text("gen_random_uuid()")
    )
    club_id: Mapped[UUID] = mapped_column(
        Uuid,
        ForeignKey("clubs.id", name="fk_club_gallery_club_id", ondelete="CASCADE"),
        nullable=False,
    )
    position: Mapped[int] = mapped_column(SmallInteger, nullable=False)
    image_url: Mapped[str] = mapped_column(Text, nullable=False)
