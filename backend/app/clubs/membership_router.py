"""Student applications and club-scoped membership review."""
from datetime import datetime
from typing import Literal
from uuid import UUID

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel, ConfigDict
from sqlalchemy import select

from app.auth.tokens import utcnow
from app.clubs.management_router import DB, Page, Student, _managed_club
from app.models.club import Club, ClubApprovalStatus
from app.models.interview import InterviewCancellation, InterviewDay, InterviewSelection
from app.models.membership_application import MembershipApplication as Application
from app.models.user import User
from app.notifications.service import add_notification

router = APIRouter(prefix="/api/v1", tags=["Membership applications"])
PAGE_SIZE = 20


class ApplicationView(BaseModel):
    id: UUID
    club_id: UUID
    club_name: str
    applicant_name: str
    status: str
    submitted_at: datetime
    interview_required_at: datetime | None
    accepted_at: datetime | None
    interview_booking: dict[str, object] | None = None


class ApplicationPage(BaseModel):
    applications: list[ApplicationView]
    has_more: bool


class Decision(BaseModel):
    model_config = ConfigDict(extra="forbid")
    decision: Literal["interview_required", "accepted", "rejected"]


def _view(application: Application, club_name: str, applicant_name: str):
    return ApplicationView(
        id=application.id, club_id=application.club_id, club_name=club_name,
        applicant_name=applicant_name, status=application.status,
        submitted_at=application.submitted_at,
        interview_required_at=application.interview_required_at,
        accepted_at=application.accepted_at,
    )


def _list(db: DB, conditions, page: int, *, oldest_first: bool = False):
    order = (
        (Application.submitted_at.asc(), Application.id.asc()) if oldest_first
        else (Application.submitted_at.desc(), Application.id.desc())
    )
    rows = db.execute(
        select(Application, Club.name, User.full_name)
        .join(Club, Club.id == Application.club_id)
        .join(User, User.id == Application.student_id)
        .where(*conditions).order_by(*order)
        .offset((page - 1) * PAGE_SIZE).limit(PAGE_SIZE + 1)
    ).all()
    return ApplicationPage(
        applications=[_view(*row) for row in rows[:PAGE_SIZE]],
        has_more=len(rows) > PAGE_SIZE,
    )


@router.post("/clubs/{club_id}/applications", response_model=ApplicationView, status_code=201)
def apply(club_id: UUID, identity: Student, db: DB):
    club = db.scalar(select(Club).where(
        Club.id == club_id, Club.is_active.is_(True),
        Club.approval_status == ClubApprovalStatus.APPROVED,
    ).with_for_update())
    if club is None:
        raise HTTPException(404, "Club not found.")
    existing = db.scalar(select(Application).where(
        Application.club_id == club_id, Application.student_id == identity.user.id,
    ).with_for_update())
    if existing is not None:
        message = (
            "Your previous application was declined. You cannot apply again."
            if existing.status == "rejected"
            else "You already have a membership application for this club."
        )
        raise HTTPException(409, message)
    application = Application(club_id=club_id, student_id=identity.user.id)
    db.add(application)
    db.flush()
    result = _view(application, club.name, identity.user.full_name)
    db.commit()
    return result


@router.get("/me/applications", response_model=ApplicationPage)
def my_applications(
    identity: Student, db: DB, page: Page = 1, club_id: UUID | None = None,
):
    conditions = [Application.student_id == identity.user.id]
    if club_id is not None:
        conditions.append(Application.club_id == club_id)
    result = _list(db, conditions, page)
    _include_interview_bookings(db, result)
    return result


def _interview_display_start(day: InterviewDay) -> datetime:
    from datetime import time, timedelta, timezone

    minute = min((period["start_minute"] for period in day.periods), default=720)
    return datetime.combine(day.day, time.min, timezone.utc) + timedelta(minutes=minute)


def _include_interview_bookings(db: DB, result: ApplicationPage) -> None:
    now = utcnow()
    for item in result.applications:
        latest = db.execute(
            select(InterviewSelection, InterviewDay, InterviewCancellation.reason)
            .join(InterviewDay, InterviewDay.id == InterviewSelection.day_id)
            .outerjoin(
                InterviewCancellation,
                InterviewCancellation.id == InterviewSelection.cancellation_id,
            )
            .where(InterviewSelection.application_id == item.id)
            .order_by(InterviewSelection.selected_at.desc(), InterviewSelection.id.desc())
            .limit(1)
        ).first()
        if latest is None:
            continue
        selection, day, reason = latest
        if selection.released_at is not None and selection.cancellation_id is None:
            continue
        status = (
            "cancelled" if selection.cancellation_id is not None
            else selection.attendance if selection.attendance is not None
            else "confirmed" if selection.published_at is not None
            else "expired" if selection.expired_at is not None or day.day < now.date()
            else "unscheduled"
        )
        item.interview_booking = {
            "day_id": str(day.id),
            "day": day.day,
            "display_starts_at": _interview_display_start(day),
            "status": status,
            "starts_at": selection.starts_at,
            "ends_at": selection.ends_at,
            "cancellation_reason": reason,
        }


@router.get("/me/memberships", response_model=ApplicationPage)
def my_memberships(identity: Student, db: DB, page: Page = 1):
    return _list(db, (Application.student_id == identity.user.id, Application.status == "accepted"), page)


@router.get("/club-admin/clubs/{club_id}/applications", response_model=ApplicationPage)
def club_applications(club_id: UUID, identity: Student, db: DB, page: Page = 1):
    _managed_club(db, club_id, identity.user.id)
    result = _list(db, (Application.club_id == club_id,), page, oldest_first=True)
    _include_interview_bookings(db, result)
    return result


@router.post("/club-admin/clubs/{club_id}/applications/{application_id}/decision",
             response_model=ApplicationView)
def review_application(club_id: UUID, application_id: UUID, data: Decision, identity: Student, db: DB):
    club = _managed_club(db, club_id, identity.user.id)
    application = db.scalar(select(Application).where(
        Application.id == application_id, Application.club_id == club_id,
    ).with_for_update())
    if application is None:
        raise HTTPException(404, "Application not found.")
    if application.student_id == identity.user.id:
        raise HTTPException(403, "You cannot review your own application.")
    if application.status != "pending":
        raise HTTPException(409, "This application already has a review decision.")
    application.status = data.decision
    if data.decision == "accepted":
        application.accepted_at = utcnow()
    elif data.decision == "interview_required":
        application.interview_required_at = utcnow()
    student = db.get(User, application.student_id)
    result = _view(application, club.name, student.full_name)
    kind, message = {
        "accepted": (
            "membership_accepted",
            f"Your membership application to {club.name} was accepted.",
        ),
        "rejected": (
            "membership_rejected",
            f"Your membership application to {club.name} was declined.",
        ),
        "interview_required": (
            "interview_required",
            f"{club.name} requires an interview for your membership application.",
        ),
    }[data.decision]
    add_notification(
        db,
        user_id=application.student_id,
        transition_key=f"membership:{application.id}:{data.decision}",
        kind=kind,
        message=message,
        entity_type="application",
        entity_id=str(application.id),
        target={
            "application_id": str(application.id),
            "club_id": str(club.id),
            "club_name": club.name,
        },
    )
    db.commit()
    return result
