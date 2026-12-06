"""Write notification rows in the same transaction as their state change."""

from uuid import UUID

from sqlalchemy.orm import Session

from app.models.notification import InAppNotification


def add_notification(
    db: Session,
    *,
    user_id: UUID,
    transition_key: str,
    kind: str,
    message: str,
    entity_type: str,
    entity_id: str,
    target: dict,
) -> None:
    db.add(
        InAppNotification(
            user_id=user_id,
            transition_key=transition_key,
            kind=kind,
            message=message,
            entity_type=entity_type,
            entity_id=entity_id,
            target=target,
        )
    )
