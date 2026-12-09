"""CAMP-11: PostgreSQL-backed TDD for submitting drafts for Student Affairs approval.

The imported fixtures own the same disposable, non-default-port PostgreSQL setup as
CAMP-10. No test may target campusconnect_db or port 5432.
"""

from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from threading import Barrier
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import text

from app.main import app
from test_event_creation import (
    draft_client,
    draft_test_engine,
    grant_admin,
    payload,
    scenario,
    synthetic_test_password_hash,
)


def submit(client, club_id, event_id, headers=None, **kwargs):
    return client.post(
        f"/api/v1/clubs/{club_id}/events/{event_id}/submit",
        headers=headers or {},
        **kwargs,
    )


@pytest.fixture
def owned_draft(draft_client, draft_test_engine, scenario):
    ids = scenario["ids"]
    grant_admin(draft_test_engine, ids["club"], ids["owner"])
    created = draft_client.post(
        f"/api/v1/clubs/{ids['club']}/events",
        json=payload(),
        headers=scenario["headers"]["owner"],
    )
    assert created.status_code == 201, created.text
    return created.json()


def state(engine, event_id):
    with engine.connect() as connection:
        return connection.execute(
            text(
                "SELECT approval_status, is_published, club_id, updated_at "
                "FROM events WHERE id = :event_id"
            ),
            {"event_id": event_id},
        ).one()


def assert_nonpublic(draft_client, scenario, event_id):
    club_id = scenario["ids"]["club"]
    response = draft_client.get(
        f"/api/v1/clubs/{club_id}",
        headers=scenario["headers"]["owner"],
    )
    assert response.status_code == 200, response.text
    assert response.json()["events"] == []
    assert response.json()["total"] == 0
    assert event_id not in response.text


def test_draft_submits_once_and_remains_unpublished(
    draft_client, draft_test_engine, scenario, owned_draft
):
    ids = scenario["ids"]
    before = state(draft_test_engine, owned_draft["id"])
    assert (before.approval_status, before.is_published) == ("draft", False)
    result = submit(
        draft_client, ids["club"], owned_draft["id"],
        scenario["headers"]["owner"],
    )
    assert result.status_code == 200, result.text
    body = result.json()
    assert set(body) == {
        "id", "club_id", "title", "description", "venue", "starts_at",
        "ends_at", "seat_capacity", "approval_status", "is_published",
        "created_at", "updated_at", "cancelled_at", "rejection_reason",
    }
    assert body["id"] == owned_draft["id"]
    assert body["club_id"] == str(ids["club"])
    assert body["approval_status"] == "pending"
    assert body["is_published"] is False
    assert body["cancelled_at"] is None
    assert datetime.fromisoformat(body["starts_at"].replace("Z", "+00:00")).tzinfo
    after = state(draft_test_engine, owned_draft["id"])
    assert (after.approval_status, after.is_published) == ("pending", False)
    assert after.updated_at >= before.updated_at
    assert_nonpublic(draft_client, scenario, owned_draft["id"])
    repeat = submit(
        draft_client, ids["club"], owned_draft["id"],
        scenario["headers"]["owner"],
    )
    assert repeat.status_code == 409
    assert state(draft_test_engine, owned_draft["id"]).approval_status == "pending"


def test_managed_event_status_filter_tracks_current_transition(
    draft_client, scenario, owned_draft
):
    club_id = scenario["ids"]["club"]
    headers = scenario["headers"]["owner"]
    path = f"/api/v1/clubs/{club_id}/events"

    drafts = draft_client.get(path, headers=headers, params={"status": "draft"})
    assert drafts.status_code == 200, drafts.text
    assert [event["id"] for event in drafts.json()["events"]] == [owned_draft["id"]]

    submitted = submit(draft_client, club_id, owned_draft["id"], headers)
    assert submitted.status_code == 200, submitted.text
    pending = draft_client.get(path, headers=headers, params={"status": "pending"})
    assert pending.status_code == 200, pending.text
    assert [event["id"] for event in pending.json()["events"]] == [owned_draft["id"]]
    assert pending.json()["total"] == 1

    absent = draft_client.get(path, headers=headers, params={"status": "draft"})
    assert absent.status_code == 200, absent.text
    assert absent.json()["events"] == []
    assert absent.json()["total"] == 0

    invalid = draft_client.get(path, headers=headers, params={"status": "unknown"})
    assert invalid.status_code == 422


def test_cross_club_submission_is_indistinguishable_from_missing_event(
    draft_client, draft_test_engine, scenario, owned_draft
):
    ids = scenario["ids"]
    wrong_club = submit(
        draft_client, ids["other"], owned_draft["id"],
        scenario["headers"]["owner"],
    )
    nonexistent = submit(
        draft_client, ids["club"], uuid4(),
        scenario["headers"]["owner"],
    )
    assert wrong_club.status_code == nonexistent.status_code == 404
    assert wrong_club.json() == nonexistent.json()
    assert state(draft_test_engine, owned_draft["id"]).approval_status == "draft"


def test_club_admin_can_revise_rejected_event_and_resubmit(
    draft_client, draft_test_engine, scenario, owned_draft
):
    ids, headers = scenario["ids"], scenario["headers"]
    submitted = submit(
        draft_client, ids["club"], owned_draft["id"], headers["owner"]
    )
    assert submitted.status_code == 200
    rejected = draft_client.post(
        f"/api/v1/student-affairs/events/{owned_draft['id']}/review",
        headers=headers["affairs"],
        json={"decision": "reject", "reason": "Add a more specific venue."},
    )
    assert rejected.status_code == 200, rejected.text
    assert rejected.json()["rejection_reason"] == "Add a more specific venue."

    managed = draft_client.get(
        f"/api/v1/clubs/{ids['club']}/events", headers=headers["owner"]
    )
    assert managed.status_code == 200
    assert managed.json()["events"][0]["rejection_reason"] == "Add a more specific venue."
    assert_nonpublic(draft_client, scenario, owned_draft["id"])

    revised = payload()
    revised.update(
        title="Revised Robotics Workshop",
        description="A detailed robotics session",
        venue="Engineering Hall, Room 204",
        seat_capacity=32,
    )
    updated = draft_client.put(
        f"/api/v1/clubs/{ids['club']}/events/{owned_draft['id']}",
        json=revised,
        headers=headers["owner"],
    )
    assert updated.status_code == 200, updated.text
    assert updated.json()["approval_status"] == "draft"
    assert updated.json()["is_published"] is False
    assert updated.json()["rejection_reason"] is None
    assert updated.json()["title"] == "Revised Robotics Workshop"
    assert updated.json()["venue"] == "Engineering Hall, Room 204"

    resubmitted = submit(
        draft_client, ids["club"], owned_draft["id"], headers["owner"]
    )
    assert resubmitted.status_code == 200
    assert resubmitted.json()["approval_status"] == "pending"
    assert resubmitted.json()["rejection_reason"] is None
    assert_nonpublic(draft_client, scenario, owned_draft["id"])


def test_event_edit_is_club_scoped_and_pending_submissions_are_locked(
    draft_client, draft_test_engine, scenario, owned_draft
):
    ids, headers = scenario["ids"], scenario["headers"]
    revised = payload()
    wrong_club = draft_client.put(
        f"/api/v1/clubs/{ids['other']}/events/{owned_draft['id']}",
        json=revised,
        headers=headers["owner"],
    )
    missing = draft_client.put(
        f"/api/v1/clubs/{ids['club']}/events/{uuid4()}",
        json=revised,
        headers=headers["owner"],
    )
    assert wrong_club.status_code == missing.status_code == 404
    assert wrong_club.json() == missing.json()
    not_an_admin = draft_client.put(
        f"/api/v1/clubs/{ids['club']}/events/{owned_draft['id']}",
        json=revised,
        headers=headers["student"],
    )
    assert not_an_admin.status_code == 404
    assert not_an_admin.json() == missing.json()

    assert submit(
        draft_client, ids["club"], owned_draft["id"], headers["owner"]
    ).status_code == 200
    locked = draft_client.put(
        f"/api/v1/clubs/{ids['club']}/events/{owned_draft['id']}",
        json=revised,
        headers=headers["owner"],
    )
    assert locked.status_code == 409
    assert state(draft_test_engine, owned_draft["id"]).approval_status == "pending"



def test_revoked_other_club_membership_does_not_authorize_submission(
    draft_client, draft_test_engine, scenario, owned_draft
):
    ids = scenario["ids"]
    grant_admin(draft_test_engine, ids["other"], ids["owner"])
    created = draft_client.post(
        f"/api/v1/clubs/{ids['other']}/events",
        json=payload(),
        headers=scenario["headers"]["owner"],
    )
    assert created.status_code == 201, created.text
    other_id = created.json()["id"]
    with draft_test_engine.begin() as connection:
        connection.execute(
            text(
                "DELETE FROM club_administrators "
                "WHERE club_id=:club AND user_id=:user"
            ),
            {"club": ids["other"], "user": ids["owner"]},
        )
    response = submit(
        draft_client, ids["other"], other_id,
        scenario["headers"]["owner"],
    )
    assert response.status_code == 404
    assert state(draft_test_engine, other_id).approval_status == "draft"
    assert state(draft_test_engine, owned_draft["id"]).approval_status == "draft"


def test_published_draft_cannot_be_submitted(
    draft_client, draft_test_engine, scenario, owned_draft
):
    with draft_test_engine.begin() as connection:
        connection.execute(
            text("UPDATE events SET is_published=true WHERE id=:id"),
            {"id": owned_draft["id"]},
        )
    result = submit(
        draft_client, scenario["ids"]["club"], owned_draft["id"],
        scenario["headers"]["owner"],
    )
    assert result.status_code == 409
    current = state(draft_test_engine, owned_draft["id"])
    assert current.approval_status == "draft"
    assert current.is_published is True
    assert_nonpublic(draft_client, scenario, owned_draft["id"])


def test_student_without_club_grant_cannot_submit(
    draft_client, draft_test_engine, scenario, owned_draft
):
    ids = scenario["ids"]
    response = submit(
        draft_client, ids["club"], owned_draft["id"],
        scenario["headers"]["student"],
    )
    assert response.status_code == 404
    assert state(draft_test_engine, owned_draft["id"]).approval_status == "draft"


def test_student_affairs_has_no_bypass_even_if_granted(
    draft_client, draft_test_engine, scenario, owned_draft
):
    ids = scenario["ids"]
    # A club can have only one administrator once migration 0006 is applied.
    # Replace the Student grant in test setup rather than creating a
    # contradictory second grant; Student Affairs still cannot submit.
    with draft_test_engine.begin() as connection:
        connection.execute(
            text("DELETE FROM club_administrators WHERE club_id=:id"),
            {"id": ids["club"]},
        )
    grant_admin(draft_test_engine, ids["club"], ids["affairs"])
    response = submit(
        draft_client, ids["club"], owned_draft["id"],
        scenario["headers"]["affairs"],
    )
    assert response.status_code == 403
    assert state(draft_test_engine, owned_draft["id"]).approval_status == "draft"


def test_missing_and_invalid_token_return_401(
    draft_client, draft_test_engine, scenario, owned_draft
):
    ids = scenario["ids"]
    assert submit(draft_client, ids["club"], owned_draft["id"]).status_code == 401
    invalid = submit(
        draft_client, ids["club"], owned_draft["id"],
        {"Authorization": "Bearer invalid-signature"},
    )
    assert invalid.status_code == 401
    assert state(draft_test_engine, owned_draft["id"]).approval_status == "draft"


def test_inactive_club_cannot_submit_even_with_own_grant(
    draft_client, draft_test_engine, scenario, owned_draft
):
    ids = scenario["ids"]
    with draft_test_engine.begin() as connection:
        connection.execute(
            text("UPDATE clubs SET is_active = false WHERE id = :id"),
            {"id": ids["club"]},
        )
    response = submit(
        draft_client, ids["club"], owned_draft["id"],
        scenario["headers"]["owner"],
    )
    assert response.status_code == 404
    assert state(draft_test_engine, owned_draft["id"]).approval_status == "draft"


def test_unknown_event_returns_404(draft_client, scenario, owned_draft):
    result = submit(
        draft_client, scenario["ids"]["club"], uuid4(),
        scenario["headers"]["owner"],
    )
    assert result.status_code == 404


@pytest.mark.parametrize("status_value", ["pending", "approved", "rejected"])
def test_only_draft_can_be_submitted(
    draft_client, draft_test_engine, scenario, owned_draft, status_value
):
    ids = scenario["ids"]
    with draft_test_engine.begin() as connection:
        connection.execute(
            text("UPDATE events SET approval_status=:state WHERE id=:id"),
            {"state": status_value, "id": owned_draft["id"]},
        )
    result = submit(
        draft_client, ids["club"], owned_draft["id"],
        scenario["headers"]["owner"],
    )
    assert result.status_code == 409
    current = state(draft_test_engine, owned_draft["id"])
    assert current.approval_status == status_value
    assert current.is_published is False


def test_expired_start_is_rejected_without_state_change(
    draft_client, draft_test_engine, scenario, owned_draft
):
    past_start = datetime.now(timezone.utc) - timedelta(days=2)
    with draft_test_engine.begin() as connection:
        connection.execute(
            text("UPDATE events SET starts_at=:start, ends_at=:end WHERE id=:id"),
            {
                "start": past_start,
                "end": past_start + timedelta(hours=2),
                "id": owned_draft["id"],
            },
        )
    result = submit(
        draft_client, scenario["ids"]["club"], owned_draft["id"],
        scenario["headers"]["owner"],
    )
    assert result.status_code == 422
    assert state(draft_test_engine, owned_draft["id"]).approval_status == "draft"


def test_unexpected_payload_cannot_approve_or_publish(
    draft_client, draft_test_engine, scenario, owned_draft
):
    result = submit(
        draft_client, scenario["ids"]["club"], owned_draft["id"],
        scenario["headers"]["owner"],
        json={"approval_status": "approved", "is_published": True},
    )
    assert result.status_code == 422
    assert result.json() == {"detail": "Request body is not allowed"}
    current = state(draft_test_engine, owned_draft["id"])
    assert current.approval_status == "draft"
    assert current.is_published is False



@pytest.mark.parametrize("unexpected_json", [{}, {"is_published": False}, []])
def test_any_request_body_is_rejected_without_state_change(
    draft_client, draft_test_engine, scenario, owned_draft, unexpected_json
):
    result = submit(
        draft_client, scenario["ids"]["club"], owned_draft["id"],
        scenario["headers"]["owner"],
        json=unexpected_json,
    )
    assert result.status_code == 422
    assert result.json() == {"detail": "Request body is not allowed"}
    current = state(draft_test_engine, owned_draft["id"])
    assert current.approval_status == "draft"
    assert current.is_published is False

def test_concurrent_submissions_have_single_winner(
    draft_client, draft_test_engine, scenario, owned_draft
):
    ids = scenario["ids"]
    barrier = Barrier(2, timeout=15)

    def attempt():
        with TestClient(app) as client:
            barrier.wait()
            response = submit(
                client, ids["club"], owned_draft["id"],
                scenario["headers"]["owner"],
            )
            return response.status_code, response.json()

    with ThreadPoolExecutor(max_workers=2) as executor:
        futures = [executor.submit(attempt) for _ in range(2)]
        outcomes = [future.result(timeout=30) for future in futures]

    assert sorted(code for code, _ in outcomes) == [200, 409], outcomes
    assert any(
        body.get("approval_status") == "pending" and body.get("is_published") is False
        for code, body in outcomes if code == 200
    )
    current = state(draft_test_engine, owned_draft["id"])
    assert current.approval_status == "pending"
    assert current.is_published is False
    assert_nonpublic(draft_client, scenario, owned_draft["id"])


def test_submit_endpoint_openapi_auth_contract():
    operation = app.openapi()["paths"]["/api/v1/clubs/{club_id}/events/{event_id}/submit"]["post"]
    assert operation["security"] == [{"HTTPBearer": []}]
    assert {"200", "401", "403", "404", "409", "422"} <= set(operation["responses"])
    assert {p["name"] for p in operation["parameters"]} == {"club_id", "event_id"}


@pytest.mark.parametrize("approval_state", ["pending", "rejected"])
def test_unapproved_active_club_cannot_submit_existing_draft(
    draft_client, draft_test_engine, scenario, owned_draft, approval_state
):
    ids, headers = scenario["ids"], scenario["headers"]
    with draft_test_engine.begin() as connection:
        connection.execute(
            text("UPDATE clubs SET approval_status=:state WHERE id=:id"),
            {"state": approval_state, "id": ids["club"]},
        )
    result = submit(draft_client, ids["club"], owned_draft["id"], headers["owner"])
    assert result.status_code == 404
    assert result.json() == {"detail": "Club or event not found"}
    assert state(draft_test_engine, owned_draft["id"]).approval_status == "draft"
    # Membership is not deleted merely because approval was withdrawn.
    with draft_test_engine.connect() as connection:
        assert connection.execute(
            text("SELECT count(*) FROM club_administrators WHERE club_id=:id"),
            {"id": ids["club"]},
        ).scalar_one() == 1
    # A previously verified Student cannot create another draft either.
    denied = draft_client.post(
        f"/api/v1/clubs/{ids['club']}/events",
        headers=headers["owner"],
        json=payload(),
    )
    assert denied.status_code == 404


def test_club_admin_access_requires_current_approval_at_submission_time(
    draft_client, draft_test_engine, scenario, owned_draft
):
    ids, headers = scenario["ids"], scenario["headers"]
    before = submit(draft_client, ids["club"], owned_draft["id"], headers["student"])
    assert before.status_code == 404
    with draft_test_engine.begin() as connection:
        connection.execute(
            text("UPDATE clubs SET approval_status='rejected' WHERE id=:id"),
            {"id": ids["club"]},
        )
    rejected = submit(draft_client, ids["club"], owned_draft["id"], headers["owner"])
    assert rejected.status_code == 404
    with draft_test_engine.begin() as connection:
        connection.execute(
            text("UPDATE clubs SET approval_status='approved' WHERE id=:id"),
            {"id": ids["club"]},
        )
    allowed = submit(draft_client, ids["club"], owned_draft["id"], headers["owner"])
    assert allowed.status_code == 200
    assert allowed.json()["approval_status"] == "pending"
    assert allowed.json()["is_published"] is False
