"""CAMP-14/17: authenticated Student RSVP, FIFO waitlist and cancellation."""

from datetime import datetime, timezone
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Path, Response, status
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.auth.dependencies import AuthenticatedIdentity, current_identity
from app.database import get_db
from app.events.reservation_schemas import (
    EventReservationResponse,
    MyReservationsResponse,
    ReservedEventDetails,
)
from app.models.club import Club, ClubApprovalStatus
from app.models.event import Event, EventApprovalStatus
from app.models.event_reservation import EventReservation
from app.models.user import AccountType, User
from app.notifications.service import add_notification

router = APIRouter(prefix="/api/v1", tags=["Student Event Reservations"])

_CONFIRMED = "confirmed"
_WAITLISTED = "waitlisted"


def _require_student(identity: AuthenticatedIdentity) -> None:
    if identity.user.account_type != AccountType.STUDENT:
        raise HTTPException(status_code=403, detail="Student account required")


def _event_and_club(db: Session, event_id: UUID, *, lock_event: bool):
    if lock_event:
        # Use the same lock order as club archive and club scoped writes:
        # Club first, then Event. This serializes archive vs RSVP without a
        # cycle where each transaction holds one row and waits for the other.
        club_id = db.scalar(select(Event.club_id).where(Event.id == event_id))
        if club_id is None:
            return None
        club = db.scalar(select(Club).where(Club.id == club_id).with_for_update())
        event = db.scalar(select(Event).where(Event.id == event_id).with_for_update())
        if club is None or event is None:
            return None
        return event, club
    statement = (
        select(Event, Club)
        .join(Club, Club.id == Event.club_id)
        .where(Event.id == event_id)
    )
    return db.execute(statement).first()


def _is_reservable(event: Event, club: Club) -> bool:
    return (
        event.cancelled_at is None
        and event.approval_status == EventApprovalStatus.APPROVED
        and event.is_published
        and event.starts_at > datetime.now(timezone.utc)
        and club.is_active
        and club.approval_status == ClubApprovalStatus.APPROVED
    )


def _waitlist_position(db: Session, reservation: EventReservation) -> int:
    """Return the 1-based position among active Student waitlist entries."""
    position = db.scalar(
        select(func.count(EventReservation.id))
        .join(User, User.id == EventReservation.user_id)
        .where(
            EventReservation.event_id == reservation.event_id,
            EventReservation.status == _WAITLISTED,
            EventReservation.id <= reservation.id,
            User.is_active.is_(True),
            User.account_type == AccountType.STUDENT,
        )
    )
    return int(position or 0)


def _reservation_response(
    db: Session, reservation: EventReservation, event: Event
) -> EventReservationResponse:
    reservation_status = "cancelled" if event.cancelled_at is not None else reservation.status
    return EventReservationResponse(
        event_id=reservation.event_id,
        status=reservation_status,
        waitlist_position=(
            _waitlist_position(db, reservation)
            if reservation_status == _WAITLISTED
            else None
        ),
        event=ReservedEventDetails.model_validate(event),
    )


def _promote_next_waitlisted(db: Session, event_id: UUID) -> EventReservation | None:
    """Promote the earliest still-active Student in this event's FIFO queue."""
    next_reservation = db.scalar(
        select(EventReservation)
        .join(User, User.id == EventReservation.user_id)
        .where(
            EventReservation.event_id == event_id,
            EventReservation.status == _WAITLISTED,
            User.is_active.is_(True),
            User.account_type == AccountType.STUDENT,
        )
        .order_by(EventReservation.id.asc())
        .limit(1)
        .with_for_update(of=EventReservation)
    )
    if next_reservation is not None:
        next_reservation.status = _CONFIRMED
    return next_reservation


@router.post(
    "/events/{event_id}/reservations",
    response_model=EventReservationResponse,
    status_code=status.HTTP_201_CREATED,
    responses={
        401: {"description": "Missing, expired or revoked session"},
        403: {"description": "Student account required"},
        404: {"description": "Event is not available for reservation"},
        409: {"description": "Student already has an active reservation"},
    },
    summary="Reserve a confirmed seat or join the event waitlist",
)
def reserve_event(
    event_id: Annotated[UUID, Path(description="Published event UUID")],
    identity: Annotated[AuthenticatedIdentity, Depends(current_identity)],
    db: Annotated[Session, Depends(get_db)],
) -> EventReservationResponse:
    _require_student(identity)

    locked = _event_and_club(db, event_id, lock_event=True)
    if locked is None:
        raise HTTPException(status_code=404, detail="Event not found or unavailable")
    event, club = locked
    if not _is_reservable(event, club):
        raise HTTPException(status_code=404, detail="Event not found or unavailable")

    existing = db.scalar(
        select(EventReservation).where(
            EventReservation.event_id == event.id,
            EventReservation.user_id == identity.user.id,
        )
    )
    if existing is not None:
        raise HTTPException(status_code=409, detail="Already reserved for this event")

    confirmed_count = db.scalar(
        select(func.count(EventReservation.id)).where(
            EventReservation.event_id == event.id,
            EventReservation.status == _CONFIRMED,
        )
    ) or 0
    reservation = EventReservation(
        event_id=event.id,
        user_id=identity.user.id,
        status=(_CONFIRMED if confirmed_count < event.seat_capacity else _WAITLISTED),
    )
    db.add(reservation)
    try:
        db.flush()
    except IntegrityError:
        db.rollback()
        raise HTTPException(status_code=409, detail="Already reserved for this event") from None

    response = _reservation_response(db, reservation, event)
    db.commit()
    return response


@router.delete(
    "/events/{event_id}/reservations",
    status_code=status.HTTP_204_NO_CONTENT,
    responses={
        401: {"description": "Missing, expired or revoked session"},
        403: {"description": "Student account required"},
        404: {"description": "Reservation not found for this Student"},
    },
    summary="Cancel the current Student's event reservation",
)
def cancel_event_reservation(
    event_id: Annotated[UUID, Path(description="Event UUID")],
    identity: Annotated[AuthenticatedIdentity, Depends(current_identity)],
    db: Annotated[Session, Depends(get_db)],
) -> Response:
    _require_student(identity)

    locked = _event_and_club(db, event_id, lock_event=True)
    if locked is None:
        raise HTTPException(status_code=404, detail="Reservation not found")
    event, club = locked
    reservation = db.scalar(
        select(EventReservation)
        .where(
            EventReservation.event_id == event.id,
            EventReservation.user_id == identity.user.id,
        )
        .with_for_update()
    )
    if reservation is None:
        raise HTTPException(status_code=404, detail="Reservation not found")
    if event.cancelled_at is not None or reservation.status == "cancelled":
        raise HTTPException(status_code=409, detail="This event reservation was cancelled")

    waitlist_before = db.scalars(
        select(EventReservation)
        .join(User, User.id == EventReservation.user_id)
        .where(
            EventReservation.event_id == event.id,
            EventReservation.status == _WAITLISTED,
            User.is_active.is_(True),
            User.account_type == AccountType.STUDENT,
        )
        .order_by(EventReservation.id.asc())
        .with_for_update(of=EventReservation)
    ).all()
    previous_positions = {
        item.id: position for position, item in enumerate(waitlist_before, start=1)
    }
    released_confirmed_seat = reservation.status == _CONFIRMED
    db.delete(reservation)
    db.flush()
    promoted = None
    if (
        released_confirmed_seat
        and _is_reservable(event, club)
    ):
        db.flush()
        confirmed_count = db.scalar(
            select(func.count(EventReservation.id)).where(
                EventReservation.event_id == event.id,
                EventReservation.status == _CONFIRMED,
            )
        ) or 0
        if confirmed_count < event.seat_capacity:
            promoted = _promote_next_waitlisted(db, event.id)

    if promoted is not None:
        add_notification(
            db,
            user_id=promoted.user_id,
            transition_key=f"reservation:{promoted.id}:confirmed",
            kind="reservation_confirmed",
            message=f"Your reservation for {event.title} is now confirmed.",
            entity_type="reservation",
            entity_id=str(promoted.id),
            target={
                "reservation_id": promoted.id,
                "event_id": str(event.id),
                "club_id": str(club.id),
            },
        )

    waitlist_after = db.scalars(
        select(EventReservation)
        .join(User, User.id == EventReservation.user_id)
        .where(
            EventReservation.event_id == event.id,
            EventReservation.status == _WAITLISTED,
            User.is_active.is_(True),
            User.account_type == AccountType.STUDENT,
        )
        .order_by(EventReservation.id.asc())
    ).all()
    for position, item in enumerate(waitlist_after, start=1):
        previous = previous_positions.get(item.id)
        if previous is None or previous == position:
            continue
        add_notification(
            db,
            user_id=item.user_id,
            transition_key=(
                f"reservation:{item.id}:waitlist:{previous}-to-{position}:"
                f"after-cancel:{reservation.id}"
            ),
            kind="reservation_waitlist_position",
            message=(
                f"Your waitlist position for {event.title} changed from "
                f"{previous} to {position}."
            ),
            entity_type="reservation",
            entity_id=str(item.id),
            target={
                "reservation_id": item.id,
                "event_id": str(event.id),
                "club_id": str(club.id),
            },
        )

    db.commit()
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.get(
    "/me/reservations",
    response_model=MyReservationsResponse,
    responses={
        401: {"description": "Missing, expired or revoked session"},
        403: {"description": "Student account required"},
    },
    summary="List the current Student's confirmed and waitlisted events",
)
def my_event_reservations(
    identity: Annotated[AuthenticatedIdentity, Depends(current_identity)],
    db: Annotated[Session, Depends(get_db)],
) -> MyReservationsResponse:
    _require_student(identity)
    rows = db.execute(
        select(EventReservation, Event)
        .join(Event, Event.id == EventReservation.event_id)
        .where(EventReservation.user_id == identity.user.id)
        .order_by(Event.starts_at.asc(), EventReservation.id.asc())
    ).all()
    return MyReservationsResponse(
        reservations=[
            _reservation_response(db, reservation, event)
            for reservation, event in rows
        ]
    )
