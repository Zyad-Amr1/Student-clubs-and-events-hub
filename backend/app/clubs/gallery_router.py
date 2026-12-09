"""Gallery browsing for visible clubs and photo management for their administrators."""

from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, ConfigDict, Field, field_validator
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.auth.dependencies import AuthenticatedIdentity, require_roles
from app.database import get_db
from app.images import MAX_IMAGE_BASE64, normalized_image
from app.models.club import Club, ClubApprovalStatus
from app.models.club_administrator import ClubAdministrator
from app.models.club_gallery_image import GALLERY_LIMIT, ClubGalleryImage
from app.models.user import AccountType

router = APIRouter(prefix="/api/v1/clubs/{club_id}/gallery", tags=["Club gallery"])
Student = Annotated[AuthenticatedIdentity, Depends(require_roles(AccountType.STUDENT))]
DB = Annotated[Session, Depends(get_db)]


class GalleryUpload(BaseModel):
    model_config = ConfigDict(extra="forbid")
    image_base64: str = Field(max_length=MAX_IMAGE_BASE64)

    @field_validator("image_base64")
    @classmethod
    def normalize_upload(cls, value: str) -> str:
        return normalized_image(value)


class GalleryImageView(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: UUID
    position: int
    image_url: str


class GalleryView(BaseModel):
    images: list[GalleryImageView]


def _visible_club(club_id: UUID):
    return select(Club).where(
        Club.id == club_id,
        Club.approval_status == ClubApprovalStatus.APPROVED,
        Club.is_active.is_(True),
    )


def _lock_managed_club(db: Session, club_id: UUID, user_id: UUID) -> None:
    club = db.scalar(
        _visible_club(club_id)
        .join(ClubAdministrator, ClubAdministrator.club_id == Club.id)
        .where(ClubAdministrator.user_id == user_id)
        .with_for_update(of=(Club, ClubAdministrator))
    )
    if club is None:
        raise HTTPException(404, "Managed club not found.")


def _photo(db: Session, club_id: UUID, image_id: UUID) -> ClubGalleryImage:
    photo = db.scalar(
        select(ClubGalleryImage).where(
            ClubGalleryImage.id == image_id,
            ClubGalleryImage.club_id == club_id,
        )
    )
    if photo is None:
        raise HTTPException(404, "Gallery image not found.")
    return photo


@router.get("", response_model=GalleryView)
def gallery(club_id: UUID, _: Student, db: DB) -> GalleryView:
    if db.scalar(_visible_club(club_id)) is None:
        raise HTTPException(404, "Club not found.")
    photos = db.scalars(
        select(ClubGalleryImage)
        .join(Club, Club.id == ClubGalleryImage.club_id)
        .where(
            ClubGalleryImage.club_id == club_id,
            Club.approval_status == ClubApprovalStatus.APPROVED,
            Club.is_active.is_(True),
        )
        .order_by(ClubGalleryImage.position)
    ).all()
    return GalleryView(images=photos)


@router.post("", response_model=GalleryImageView, status_code=201)
def add_photo(club_id: UUID, data: GalleryUpload, identity: Student, db: DB) -> GalleryImageView:
    _lock_managed_club(db, club_id, identity.user.id)
    # The club lock serializes allocations and archive operations. A unique
    # bounded position also enforces the limit independently of the API.
    used = set(
        db.scalars(select(ClubGalleryImage.position).where(ClubGalleryImage.club_id == club_id))
    )
    position = next((number for number in range(1, GALLERY_LIMIT + 1) if number not in used), None)
    if position is None:
        raise HTTPException(409, "This gallery already contains six photos.")
    photo = ClubGalleryImage(club_id=club_id, position=position, image_url=data.image_base64)
    db.add(photo)
    db.flush()
    view = GalleryImageView.model_validate(photo)
    db.commit()
    return view


@router.put("/{image_id}", response_model=GalleryImageView)
def replace_photo(
    club_id: UUID, image_id: UUID, data: GalleryUpload, identity: Student, db: DB
) -> GalleryImageView:
    _lock_managed_club(db, club_id, identity.user.id)
    photo = _photo(db, club_id, image_id)
    photo.image_url = data.image_base64
    view = GalleryImageView.model_validate(photo)
    db.commit()
    return view


@router.delete("/{image_id}", status_code=204)
def remove_photo(club_id: UUID, image_id: UUID, identity: Student, db: DB) -> Response:
    _lock_managed_club(db, club_id, identity.user.id)
    db.delete(_photo(db, club_id, image_id))
    db.commit()
    return Response(status_code=204)
