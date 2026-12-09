"""Interview availability, self-service slot booking and appointment lifecycle."""

from datetime import date, datetime, time, timedelta, timezone
from hashlib import sha256
from itertools import pairwise
from json import dumps
from typing import Literal
from uuid import UUID, uuid4

from fastapi import APIRouter, HTTPException
from pydantic import AwareDatetime, BaseModel, ConfigDict, Field, model_validator
from sqlalchemy import func, or_, select, text
from sqlalchemy.exc import IntegrityError

from app.auth.tokens import utcnow
from app.clubs.management_router import DB, Student, _managed_club
from app.models.club import Club, ClubApprovalStatus
from app.models.interview import (
    InterviewCancellation as Cancellation,
)
from app.models.interview import (
    InterviewDay as Day,
)
from app.models.interview import (
    InterviewNotice as Notice,
)
from app.models.interview import (
    InterviewSelection as Selection,
)
from app.models.membership_application import MembershipApplication as Application
from app.models.user import AccountType, User
from app.notifications.service import add_notification

router = APIRouter(prefix="/api/v1", tags=["Interviews"])
ADMIN = "/club-admin/clubs/{club_id}/interview-days"
SELF = "/me/applications/{application_id}/interview"


class Period(BaseModel):
    model_config = ConfigDict(extra="forbid")
    start_minute: int = Field(strict=True, ge=0, lt=1440)
    # A local-day window can cross UTC midnight after the client converts it.
    end_minute: int = Field(strict=True, gt=0, le=2880)


class DaySetup(BaseModel):
    model_config = ConfigDict(extra="forbid")
    # Capacity is derived from the generated slots. Keep the optional field so
    # older clients can continue to save availability during the transition.
    capacity: int | None = Field(default=None, strict=True, gt=0, le=2_147_483_647)
    duration_minutes: int = Field(strict=True, gt=0, le=1440)
    break_minutes: int = Field(strict=True, ge=0, le=120, default=5)
    start_minute: int | None = Field(default=None, strict=True, ge=0, lt=1440)
    end_minute: int | None = Field(default=None, strict=True, gt=0, le=2880)
    periods: list[Period] | None = Field(default=None, max_length=48)

    @model_validator(mode="after")
    def validate_windows(self):
        if self.start_minute is not None or self.end_minute is not None:
            if (
                self.start_minute is None
                or self.end_minute is None
                or self.periods is not None
            ):
                raise ValueError("Provide both availability times, or provide periods.")
            self.periods = [
                Period(start_minute=self.start_minute, end_minute=self.end_minute)
            ]
        if self.periods is None or not self.periods:
            raise ValueError("Configure at least one availability period.")
        self.periods.sort(key=lambda item: item.start_minute)
        previous_end = 0
        for window in self.periods:
            if (
                window.start_minute < previous_end
                or window.end_minute - window.start_minute < self.duration_minutes
            ):
                raise ValueError(
                    "Availability must not overlap and each period must fit an interview."
                )
            previous_end = window.end_minute
        return self


class DayView(BaseModel):
    id: UUID
    day: date
    capacity: int
    selected: int
    available: int
    duration_minutes: int
    break_minutes: int
    periods: list[Period]
    cancelled: bool
    display_starts_at: datetime


class AvailableSlot(BaseModel):
    starts_at: datetime
    ends_at: datetime
    available: bool
    status: Literal["available", "booked", "unavailable", "expired"]


class StudentDay(BaseModel):
    id: UUID
    day: date
    seats_available: int
    can_select: bool
    slots: list[AvailableSlot]
    availability_message: str | None = None
    display_starts_at: datetime


class BookSlot(BaseModel):
    model_config = ConfigDict(extra="forbid")
    day_id: UUID
    starts_at: AwareDatetime


class Slot(BaseModel):
    selection_id: UUID
    applicant_name: str
    status: Literal["confirmed", "cancelled", "expired", "attended", "no_show"]
    starts_at: datetime | None = None
    ends_at: datetime | None = None
    cancellation_reason: str | None = None


class CancelTarget(BaseModel):
    model_config = ConfigDict(extra="forbid")
    scope: Literal["day", "period", "appointment"]
    selection_id: UUID | None = None
    period: Period | None = None

    @model_validator(mode="after")
    def validate_target(self):
        if (self.selection_id is not None) != (self.scope == "appointment") or (
            (self.period is not None) != (self.scope == "period")
        ):
            raise ValueError("Choose a target matching the cancellation scope.")
        return self


class CancelRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    target: CancelTarget
    preview_token: str = Field(pattern="^[a-f0-9]{64}$")
    reason: str = Field(min_length=1, max_length=1000)

    @model_validator(mode="after")
    def validate_reason(self):
        if "\x00" in self.reason:
            raise ValueError("Reason contains an invalid character.")
        return self


class Attendance(BaseModel):
    model_config = ConfigDict(extra="forbid")
    status: Literal["attended", "no_show"]


def _day(db: DB, club_id: UUID, day_id: UUID) -> Day:
    day = db.scalar(select(Day).where(Day.club_id == club_id, Day.id == day_id))
    if day is None:
        raise HTTPException(404, "Interview day not found.")
    return day


def _active_count(db: DB, day_id: UUID) -> int:
    query = (
        select(func.count())
        .select_from(Selection)
        .where(
            Selection.day_id == day_id,
            Selection.released_at.is_(None),
            Selection.published_at.is_not(None),
        )
    )
    return db.scalar(query)


def _admin_view(db: DB, day: Day, count: int) -> DayView:
    now = utcnow()
    capacity = _slot_count(day.periods, day.duration_minutes, day.break_minutes)
    available = _available_count(db, day, now)
    return DayView(
        id=day.id,
        day=day.day,
        capacity=capacity,
        selected=count,
        available=available,
        duration_minutes=day.duration_minutes,
        break_minutes=day.break_minutes,
        periods=day.periods,
        cancelled=day.cancelled_at is not None,
        display_starts_at=_display_start(day),
    )


def _at(day: date, minute: int) -> datetime:
    return datetime.combine(day, time.min, timezone.utc) + timedelta(minutes=minute)


def _day_end(day: Day) -> datetime:
    return _at(
        day.day,
        max((period["end_minute"] for period in day.periods), default=1440),
    )


def _slot_count(periods, duration_minutes: int, break_minutes: int) -> int:
    count = 0
    previous_end = None
    for period in sorted(periods, key=lambda item: item["start_minute"]):
        start = period["start_minute"]
        if previous_end is not None:
            start = max(start, previous_end + break_minutes)
        until = period["end_minute"]
        while start + duration_minutes <= until:
            count += 1
            previous_end = start + duration_minutes
            start = previous_end + break_minutes
    return count


def _generated_slots(day: Day) -> list[tuple[datetime, datetime]]:
    duration = timedelta(minutes=day.duration_minutes)
    separation = timedelta(minutes=day.break_minutes)
    slots = []
    for period in sorted(day.periods, key=lambda item: item["start_minute"]):
        start = _at(day.day, period["start_minute"])
        if slots and start < slots[-1][1] + separation:
            start = slots[-1][1] + separation
        until = _at(day.day, period["end_minute"])
        while start + duration <= until:
            end = start + duration
            slots.append((start, end))
            start = end + separation
    return slots


def _available_count(db: DB, day: Day, now: datetime) -> int:
    if day.cancelled_at is not None:
        return 0
    day_end = _day_end(day)
    bookings = db.execute(
        select(Selection.starts_at, Selection.ends_at)
        .join(Day, Day.id == Selection.day_id)
        .where(
            Day.club_id == day.club_id,
            Selection.published_at.is_not(None),
            Selection.released_at.is_(None),
            Selection.starts_at < day_end,
            Selection.ends_at > _at(day.day, 0),
        )
    ).all()
    separation = timedelta(minutes=day.break_minutes)
    return sum(
        start >= now
        and not any(
            start < busy_end + separation and busy_start < end + separation
            for busy_start, busy_end in bookings
        )
        for start, end in _generated_slots(day)
    )


def _display_start(day: Day) -> datetime:
    return _at(
        day.day, min((period["start_minute"] for period in day.periods), default=720)
    )


def _notify(
    db: DB,
    application_id: UUID,
    kind: str,
    event_id: UUID,
    message: str,
    *,
    event_key: str | None = None,
):
    application = db.get(Application, application_id)
    if application is None:
        return
    club = db.get(Club, application.club_id)
    if club is None:
        return
    db.add(
        Notice(
            application_id=application_id,
            kind=kind,
            event_key=event_key or f"{kind}:{event_id}",
            message=message,
        )
    )
    notification_kind = {
        "day_posted": "interview_day_available",
        "confirmed": "interview_appointment_published",
        "cancelled": "interview_appointment_cancelled",
    }.get(kind)
    if notification_kind is None:
        return
    add_notification(
        db,
        user_id=application.student_id,
        transition_key=(
            f"interview:{event_key or f'{kind}:{event_id}'}:{application_id}"
        ),
        kind=notification_kind,
        message=message,
        entity_type="interview",
        entity_id=str(event_id),
        target={
            "application_id": str(application.id),
            "club_id": str(club.id),
            "club_name": club.name,
            "related_id": str(event_id),
        },
    )


def _status(selection: Selection, day: Day, now: datetime) -> str:
    if selection.cancellation_id is not None:
        return "cancelled"
    if selection.attendance is not None:
        return selection.attendance
    if selection.published_at is not None:
        return "confirmed"
    if selection.expired_at is not None or (
        selection.released_at is None and _day_end(day) <= now
    ):
        return "expired"
    return "unscheduled" if selection.released_at is None else "withdrawn"


def _availability_message(day: Day, now: datetime) -> str:
    if day.cancelled_at is not None:
        return "This interview day was cancelled. Choose another day."
    if _day_end(day) <= now:
        return "This interview day has ended. Choose another day."
    if not day.periods:
        return "The club has not configured an availability period for this day."
    return "No availability period can fit the configured interview duration."


def _bookable_slots(
    db: DB, day: Day, student_id: UUID, now: datetime
) -> list[AvailableSlot]:
    if day.cancelled_at is not None:
        return []
    day_start, day_end = _at(day.day, 0), _day_end(day)
    bookings = db.execute(
        select(Selection, Application.club_id, Application.student_id)
        .join(Application, Application.id == Selection.application_id)
        .where(
            Selection.published_at.is_not(None),
            Selection.released_at.is_(None),
            Selection.starts_at < day_end,
            Selection.ends_at > day_start,
        )
    ).all()
    same_club = [
        (selection.starts_at, selection.ends_at)
        for selection, club_id, _ in bookings
        if club_id == day.club_id
    ]
    day_booked_count = sum(selection.day_id == day.id for selection, _, _ in bookings)
    day_is_full = day_booked_count >= _slot_count(
        day.periods, day.duration_minutes, day.break_minutes
    )
    student_busy = [
        (selection.starts_at, selection.ends_at)
        for selection, _, booked_student_id in bookings
        if booked_student_id == student_id
    ]
    separation = timedelta(minutes=day.break_minutes)
    result = []
    for start, end in _generated_slots(day):
        exact_booking = any(
            start < busy_end and busy_start < end for busy_start, busy_end in same_club
        )
        conflict = any(
            start < busy_end + separation and busy_start < end + separation
            for busy_start, busy_end in same_club
        ) or any(
            start < busy_end and busy_start < end
            for busy_start, busy_end in student_busy
        )
        if start < now:
            status = "expired"
        elif exact_booking:
            status = "booked"
        elif day_is_full or conflict:
            status = "unavailable"
        else:
            status = "available"
        result.append(
            AvailableSlot(
                starts_at=start,
                ends_at=end,
                available=status == "available",
                status=status,
            )
        )
    return result


def _student_day(db: DB, day: Day, student_id: UUID, now: datetime) -> StudentDay:
    slots = _bookable_slots(db, day, student_id, now)
    remaining = sum(slot.available for slot in slots)
    has_availability = remaining > 0
    return StudentDay(
        id=day.id,
        day=day.day,
        display_starts_at=_display_start(day),
        seats_available=remaining,
        can_select=remaining > 0 and has_availability,
        slots=slots,
        availability_message=(
            "This interview availability has ended. Choose another day."
            if slots and all(slot.status == "expired" for slot in slots)
            else "This interview day is fully booked."
            if slots and remaining == 0
            else _availability_message(day, now)
            if not slots
            else None
        ),
    )


def _release_unpublished(selection: Selection, day: Day, now: datetime):
    selection.released_at = now
    if _day_end(day) <= now:
        selection.expired_at = _day_end(day)


def _fits(start, end, day: date, setup: DaySetup) -> bool:
    return end - start == timedelta(minutes=setup.duration_minutes) and any(
        _at(day, p.start_minute) <= start < end <= _at(day, p.end_minute)
        for p in setup.periods or []
    )


@router.get(ADMIN)
def admin_days(club_id: UUID, identity: Student, db: DB) -> dict[str, list[DayView]]:
    _managed_club(db, club_id, identity.user.id)
    days = db.scalars(select(Day).where(Day.club_id == club_id).order_by(Day.day)).all()
    return {"days": [_admin_view(db, day, _active_count(db, day.id)) for day in days]}


@router.put(ADMIN + "/by-date/{day_date}", response_model=DayView)
def save_day(club_id: UUID, day_date: date, data: DaySetup, identity: Student, db: DB):
    club = _managed_club(db, club_id, identity.user.id)
    if day_date < utcnow().date() or day_date == date.max:
        raise HTTPException(422, "Choose today or a future interview date in UTC.")
    day = db.scalar(
        select(Day).where(Day.club_id == club_id, Day.day == day_date).with_for_update()
    )
    is_new = day is None
    periods = [period.model_dump() for period in data.periods or []]
    capacity = _slot_count(
        periods,
        data.duration_minutes,
        data.break_minutes,
    )
    if is_new:
        day = Day(club_id=club_id, day=day_date)
        db.add(day)
        count = 0
    else:
        previous_setup = (
            day.capacity,
            day.duration_minutes,
            day.break_minutes,
            [dict(period) for period in day.periods],
        )
        if day.cancelled_at is not None:
            raise HTTPException(
                409, "This interview day was cancelled. Publish another date."
            )
        count = _active_count(db, day.id)
        if capacity < count:
            raise HTTPException(409, "Capacity cannot be below the existing bookings.")
        confirmed = db.scalars(
            select(Selection)
            .where(
                Selection.day_id == day.id,
                Selection.published_at.is_not(None),
                Selection.released_at.is_(None),
            )
            .order_by(Selection.starts_at)
        ).all()
        if any(
            not _fits(item.starts_at, item.ends_at, day_date, data)
            for item in confirmed
        ):
            raise HTTPException(
                409, "The change would invalidate a confirmed interview."
            )
        required_gap = timedelta(minutes=data.break_minutes)
        if any(
            following.starts_at < previous.ends_at + required_gap
            for previous, following in pairwise(confirmed)
        ):
            raise HTTPException(
                409, "The change would reduce the break between confirmed interviews."
            )
    day.capacity = capacity
    day.duration_minutes = data.duration_minutes
    day.break_minutes = data.break_minutes
    day.periods = periods
    db.flush()
    current_setup = (
        day.capacity,
        day.duration_minutes,
        day.break_minutes,
        [dict(period) for period in day.periods],
    )
    availability_changed = is_new or previous_setup != current_setup
    if availability_changed:
        eligible = db.scalars(
            select(Application.id)
            .join(User, User.id == Application.student_id)
            .where(
                Application.club_id == club_id,
                Application.status == "interview_required",
                User.is_active.is_(True),
                User.account_type == AccountType.STUDENT,
            )
        )
        event_key = f"day:{uuid4()}"
        message = (
            f"{club.name} posted an interview day for {day.day.isoformat()} UTC."
            if is_new
            else f"{club.name} updated interview availability for {day.day.isoformat()} UTC."
        )
        for application_id in eligible:
            _notify(
                db,
                application_id,
                "day_posted",
                day.id,
                message,
                event_key=event_key,
            )
    response = _admin_view(db, day, count)
    db.commit()
    return response


def _owned_application(db: DB, application_id: UUID, student_id: UUID) -> Application:
    application = db.scalar(
        select(Application).where(
            Application.id == application_id,
            Application.student_id == student_id,
        )
    )
    if application is None:
        raise HTTPException(404, "Application not found.")
    return application


def _lock_bookable_application(
    db: DB, application_id: UUID, student_id: UUID
) -> Application:
    application = _owned_application(db, application_id, student_id)
    club = db.scalar(
        select(Club)
        .where(
            Club.id == application.club_id,
            Club.is_active.is_(True),
            Club.approval_status == ClubApprovalStatus.APPROVED,
        )
        .with_for_update()
    )
    if club is None:
        raise HTTPException(404, "Club not available.")
    db.refresh(application, with_for_update=True)
    if application.status != "interview_required":
        raise HTTPException(409, "This application is not eligible for an interview.")
    return application


def _selection(db: DB, application_id: UUID):
    return db.scalar(
        select(Selection).where(
            Selection.application_id == application_id,
            Selection.released_at.is_(None),
        )
    )


def _student_booking(selection: Selection, day: Day, reason: str | None, now: datetime):
    status = _status(selection, day, now)
    if status == "withdrawn":
        return None
    return {
        "day_id": day.id,
        "day": day.day,
        "display_starts_at": _display_start(day),
        "status": status,
        "cancellation_reason": reason,
        "starts_at": selection.starts_at,
        "ends_at": selection.ends_at,
    }


@router.get(SELF)
def student_interview(application_id: UUID, identity: Student, db: DB):
    application = _owned_application(db, application_id, identity.user.id)
    club = db.get(Club, application.club_id)
    if club is None or club.approval_status != ClubApprovalStatus.APPROVED:
        raise HTTPException(404, "Club not available.")
    if club.is_active and application.status != "interview_required":
        raise HTTPException(409, "This application is not eligible for an interview.")

    now = utcnow()
    history = (
        select(Selection, Day, Cancellation.reason)
        .join(Day, Day.id == Selection.day_id)
        .outerjoin(Cancellation, Cancellation.id == Selection.cancellation_id)
        .where(Selection.application_id == application.id)
    )
    if not club.is_active:
        history = history.where(Selection.cancellation_id.is_not(None))
    latest = db.execute(
        history.order_by(
            Selection.selected_at.desc(),
            Selection.id.desc(),
        ).limit(1)
    ).first()
    if not club.is_active:
        if latest is None:
            raise HTTPException(404, "Club not available.")
        return {
            "days": [],
            "booking": _student_booking(*latest, now),
            "application_status": application.status,
            "club_name": club.name,
        }

    days = db.scalars(
        select(Day)
        .where(
            Day.club_id == application.club_id,
            Day.day >= now.date() - timedelta(days=1),
            Day.cancelled_at.is_(None),
        )
        .order_by(Day.day)
    ).all()
    return {
        "days": [_student_day(db, day, application.student_id, now) for day in days],
        "booking": _student_booking(*latest, now) if latest else None,
        "application_status": application.status,
        "club_name": club.name,
    }


@router.put(SELF)
def choose_slot(application_id: UUID, data: BookSlot, identity: Student, db: DB):
    # Serialize bookings across clubs so one student cannot take overlapping
    # interviews while two club admins operate independently.
    db.execute(text("SELECT pg_advisory_xact_lock(74019205)"))
    application = _lock_bookable_application(db, application_id, identity.user.id)
    day = db.scalar(
        select(Day)
        .where(Day.club_id == application.club_id, Day.id == data.day_id)
        .with_for_update()
    )
    if day is None:
        raise HTTPException(404, "Interview day not found.")
    now = utcnow()
    if day.cancelled_at is not None:
        raise HTTPException(
            409, "This interview day was cancelled. Choose another day."
        )
    if not any(start >= now for start, _ in _generated_slots(day)):
        raise HTTPException(409, "This interview day has ended.")
    start = data.starts_at.astimezone(timezone.utc)
    current = _selection(db, application.id)
    if (
        current is not None
        and current.day_id == day.id
        and current.published_at is not None
        and current.starts_at == start
    ):
        return _student_booking(current, day, None, now)
    if current is not None and current.published_at is not None:
        raise HTTPException(409, "This interview appointment is already confirmed.")
    selected_slot = next(
        (
            (slot_start, slot_end)
            for slot_start, slot_end in _generated_slots(day)
            if slot_start == start
        ),
        None,
    )
    if selected_slot is None or start < now:
        raise HTTPException(409, "That interview slot is no longer available.")
    if _active_count(db, day.id) >= _slot_count(
        day.periods, day.duration_minutes, day.break_minutes
    ):
        raise HTTPException(
            409, "This interview day is fully booked. Choose another slot."
        )
    available = any(
        slot.starts_at == start and slot.status == "available"
        for slot in _bookable_slots(db, day, application.student_id, now)
    )
    if not available:
        raise HTTPException(409, "That interview slot is no longer available.")
    if current is not None:
        _release_unpublished(current, db.get(Day, current.day_id), now)
        db.flush()
    selection = Selection(application_id=application.id, day_id=day.id)
    db.add(selection)
    selection.day_id = day.id
    selection.starts_at, selection.ends_at = selected_slot
    selection.published_at = now
    try:
        db.flush()
    except IntegrityError as error:
        constraint = getattr(getattr(error.orig, "diag", None), "constraint_name", None)
        if constraint not in {
            "uq_interview_selections_active_day_start",
            "uq_interview_selections_active_application",
        }:
            raise
        db.rollback()
        raise HTTPException(
            409,
            "That interview slot was just booked by another student. Refresh availability.",
        ) from None
    _notify(
        db,
        application.id,
        "confirmed",
        selection.id,
        "Your interview appointment is confirmed.",
    )
    response = _student_booking(selection, day, None, now)
    db.commit()
    return response


@router.delete(SELF, status_code=204)
def withdraw_selection(application_id: UUID, identity: Student, db: DB):
    application = _lock_bookable_application(db, application_id, identity.user.id)
    current = _selection(db, application.id)
    if current is None:
        return
    if current.published_at is not None:
        raise HTTPException(409, "This interview appointment is already confirmed.")
    _release_unpublished(current, db.get(Day, current.day_id), utcnow())
    db.commit()


@router.get(ADMIN + "/{day_id}/schedule")
def preview(club_id: UUID, day_id: UUID, identity: Student, db: DB):
    _managed_club(db, club_id, identity.user.id)
    day = _day(db, club_id, day_id)
    now = utcnow()
    audits = db.scalars(
        select(Cancellation)
        .where(Cancellation.day_id == day.id)
        .order_by(Cancellation.created_at.desc(), Cancellation.id)
    ).all()
    rows = db.execute(
        select(Selection, Application, User.full_name, Cancellation.reason)
        .join(Application, Application.id == Selection.application_id)
        .join(User, User.id == Application.student_id)
        .outerjoin(Cancellation, Cancellation.id == Selection.cancellation_id)
        .where(
            Selection.day_id == day.id,
            or_(
                Selection.published_at.is_not(None),
                Selection.cancellation_id.is_not(None),
                Selection.expired_at.is_not(None),
            ),
        )
        .order_by(Selection.starts_at.asc().nulls_last(), Selection.selected_at)
    ).all()
    slots = [
        Slot(
            selection_id=selection.id,
            applicant_name=name,
            status=_status(selection, day, now),
            starts_at=selection.starts_at,
            ends_at=selection.ends_at,
            cancellation_reason=reason,
        )
        for selection, _, name, reason in rows
    ]
    return {
        "slots": slots,
        "capacity": _slot_count(day.periods, day.duration_minutes, day.break_minutes),
        "cancelled": day.cancelled_at is not None,
        "periods": day.periods,
        "cancellations": [
            {"target": row.target, "reason": row.reason, "created_at": row.created_at}
            for row in audits
        ],
    }


def _cancellation_targets(db: DB, day: Day, target: CancelTarget, now: datetime):
    if day.cancelled_at is not None:
        raise HTTPException(409, "This interview day was already cancelled.")
    query = (
        select(Selection, User.full_name)
        .join(Application, Application.id == Selection.application_id)
        .join(User, User.id == Application.student_id)
        .where(
            Selection.day_id == day.id,
            Selection.released_at.is_(None),
            Selection.attendance.is_(None),
        )
    )
    if target.scope == "appointment":
        query = query.where(
            Selection.id == target.selection_id, Selection.published_at.is_not(None)
        )
    elif target.scope == "period":
        window = target.period.model_dump()
        if window not in day.periods:
            raise HTTPException(409, "This availability period has changed.")
        query = query.where(
            Selection.published_at.is_not(None),
            Selection.starts_at < _at(day.day, window["end_minute"]),
            Selection.ends_at > _at(day.day, window["start_minute"]),
        )
    elif day.day < now.date():
        # Past unpublished selections already expired.
        query = query.where(Selection.published_at.is_not(None))

    rows = db.execute(query.order_by(Selection.id)).all()
    if target.scope == "appointment" and not rows:
        raise HTTPException(
            409,
            "Only confirmed appointments without recorded attendance can be cancelled.",
        )
    snapshot = [
        (str(selection.id), _status(selection, day, now)) for selection, _ in rows
    ]
    token = sha256(
        dumps(
            [str(day.id), target.model_dump(mode="json"), snapshot], sort_keys=True
        ).encode()
    ).hexdigest()
    return rows, token


@router.post(ADMIN + "/{day_id}/cancellation-preview")
def cancellation_preview(
    club_id: UUID, day_id: UUID, target: CancelTarget, identity: Student, db: DB
):
    _managed_club(db, club_id, identity.user.id)
    day = _day(db, club_id, day_id)
    now = utcnow()
    rows, token = _cancellation_targets(db, day, target, now)
    return {
        "preview_token": token,
        "affected": [
            {
                "selection_id": selection.id,
                "applicant_name": name,
                "status": _status(selection, day, now),
            }
            for selection, name in rows
        ],
    }


@router.post(ADMIN + "/{day_id}/cancel")
def cancel_interviews(
    club_id: UUID, day_id: UUID, data: CancelRequest, identity: Student, db: DB
):
    club = _managed_club(db, club_id, identity.user.id)
    day = _day(db, club_id, day_id)
    now = utcnow()
    rows, token = _cancellation_targets(db, day, data.target, now)
    if token != data.preview_token:
        raise HTTPException(
            409, "The affected interviews changed. Preview the cancellation again."
        )
    audit = Cancellation(
        day_id=day.id,
        actor_id=identity.user.id,
        target=data.target.model_dump(mode="json"),
        reason=data.reason,
    )
    db.add(audit)
    db.flush()
    if data.target.scope == "day":
        day.cancelled_at = now
    elif data.target.scope == "period":
        day.periods = [
            window
            for window in day.periods
            if window != data.target.period.model_dump()
        ]
    for selection, _ in rows:
        selection.released_at = now
        selection.cancellation_id = audit.id
        _notify(
            db,
            selection.application_id,
            "cancelled",
            audit.id,
            f"{club.name} cancelled your interview selection: {data.reason}",
        )
    db.commit()
    return {"cancelled_count": len(rows)}


@router.put(ADMIN + "/{day_id}/appointments/{selection_id}/attendance", status_code=204)
def record_attendance(
    club_id: UUID,
    day_id: UUID,
    selection_id: UUID,
    data: Attendance,
    identity: Student,
    db: DB,
):
    _managed_club(db, club_id, identity.user.id)
    day = _day(db, club_id, day_id)
    selection = db.scalar(
        select(Selection).where(
            Selection.id == selection_id, Selection.day_id == day.id
        )
    )
    if selection is None:
        raise HTTPException(404, "Interview appointment not found.")
    now = utcnow()
    if (
        selection.released_at is not None
        or selection.published_at is None
        or selection.ends_at > now
    ):
        raise HTTPException(409, "Attendance requires a finished, confirmed interview.")
    if selection.attendance is not None:
        if selection.attendance == data.status:
            return
        raise HTTPException(409, "Attendance was already recorded.")
    selection.attendance = data.status
    selection.attendance_by = identity.user.id
    selection.attendance_at = now
    db.commit()


@router.get("/me/interview-appointments")
def my_appointments(identity: Student, db: DB):
    rows = db.execute(
        select(Selection, Club.name, Day, Cancellation.reason)
        .join(
            Application,
            Application.id == Selection.application_id,
        )
        .join(Club, Club.id == Application.club_id)
        .join(Day, Day.id == Selection.day_id)
        .outerjoin(Cancellation, Cancellation.id == Selection.cancellation_id)
        .where(Application.student_id == identity.user.id)
        .distinct(Application.id)
        .order_by(Application.id, Selection.selected_at.desc(), Selection.id.desc())
    ).all()
    now = utcnow()
    appointments = []
    for selection, club_name, day, reason in rows:
        booking = _student_booking(selection, day, reason, now)
        if booking is not None:
            appointments.append(
                {
                    **booking,
                    "id": selection.id,
                    "application_id": selection.application_id,
                    "club_name": club_name,
                    "published_at": selection.published_at,
                    "notice": "Your interview appointment is confirmed."
                    if booking["status"] == "confirmed"
                    else None,
                }
            )
    return {
        "appointments": sorted(
            appointments, key=lambda row: (row["day"], row["club_name"])
        )
    }


@router.get("/me/interview-notices")
def my_notices(identity: Student, db: DB):
    rows = db.execute(
        select(Notice, Club.name)
        .join(
            Application,
            Application.id == Notice.application_id,
        )
        .join(Club, Club.id == Application.club_id)
        .where(
            Application.student_id == identity.user.id,
        )
        .order_by(Notice.created_at.desc(), Notice.id.desc())
    ).all()
    return {
        "notices": [
            {
                "id": notice.id,
                "application_id": notice.application_id,
                "club_name": name,
                "kind": notice.kind,
                "message": notice.message,
                "created_at": notice.created_at,
            }
            for notice, name in rows
        ]
    }
