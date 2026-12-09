"""Account isolation and acknowledgement for persistent workflow notifications."""

from app.models.notification import InAppNotification
from sqlalchemy.orm import Session

from test_event_creation import (
    draft_client,
    draft_test_engine,
    scenario,
    synthetic_test_password_hash,
)


def test_notifications_and_dismissal_are_scoped_to_the_authenticated_account(
    draft_client, draft_test_engine, scenario, synthetic_test_password_hash,
):
    ids, headers = scenario["ids"], scenario["headers"]
    with Session(draft_test_engine) as db:
        notification = InAppNotification(
            user_id=ids["student"],
            transition_key="test-transition:one",
            kind="reservation_confirmed",
            message="Your reservation is confirmed.",
            entity_type="reservation",
            entity_id="17",
            target={"event_id": "event-1"},
        )
        db.add(notification)
        db.commit()
        notification_id = str(notification.id)

    path = "/api/v1/me/notifications"
    student_feed = draft_client.get(path, headers=headers["student"])
    assert student_feed.status_code == 200
    assert [row["id"] for row in student_feed.json()["notifications"]] == [
        notification_id
    ]
    assert draft_client.get(path, headers=headers["owner"]).json()[
        "notifications"
    ] == []

    # A foreign user cannot read the notification by acknowledging its UUID.
    assert draft_client.post(
        f"{path}/{notification_id}/read", headers=headers["owner"]
    ).status_code == 204
    assert draft_client.get(path, headers=headers["student"]).json()[
        "notifications"
    ][0]["id"] == notification_id

    assert draft_client.post(
        f"{path}/{notification_id}/read", headers=headers["student"]
    ).status_code == 204
    assert draft_client.post(
        f"{path}/{notification_id}/read", headers=headers["student"]
    ).status_code == 204
    assert draft_client.get(path, headers=headers["student"]).json()[
        "notifications"
    ] == []
    assert draft_client.get(path).status_code == 401
