"""Read and dismiss unread notifications for the authenticated account."""

from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Response, status
from sqlalchemy import select, update

from app.auth.dependencies import AuthenticatedIdentity, current_identity
from app.auth.tokens import utcnow
from app.clubs.management_router import DB
from app.models.notification import InAppNotification

router = APIRouter(prefix="/api/v1/me/notifications", tags=["Notifications"])
Identity = Annotated[AuthenticatedIdentity, Depends(current_identity)]


@router.get("")
def unread_notifications(identity: Identity, db: DB) -> dict:
    rows = db.scalars(
        select(InAppNotification)
        .where(
            InAppNotification.user_id == identity.user.id,
            InAppNotification.read_at.is_(None),
        )
        .order_by(InAppNotification.created_at.asc(), InAppNotification.id.asc())
    ).all()
    return {
        "notifications": [
            {
                "id": row.id,
                "kind": row.kind,
                "message": row.message,
                "entity_type": row.entity_type,
                "entity_id": row.entity_id,
                "target": row.target,
                "created_at": row.created_at,
            }
            for row in rows
        ]
    }


@router.post("/{notification_id}/read", status_code=status.HTTP_204_NO_CONTENT)
def mark_read(
    notification_id: UUID,
    identity: Identity,
    db: DB,
) -> Response:
    db.execute(
        update(InAppNotification)
        .where(
            InAppNotification.id == notification_id,
            InAppNotification.user_id == identity.user.id,
            InAppNotification.read_at.is_(None),
        )
        .values(read_at=utcnow())
    )
    db.commit()
    return Response(status_code=status.HTTP_204_NO_CONTENT)
