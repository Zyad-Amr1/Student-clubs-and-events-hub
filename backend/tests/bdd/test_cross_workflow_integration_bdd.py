"""Executable pytest-bdd cross-workflow integration scenarios on PostgreSQL."""

from datetime import datetime, timedelta, timezone
from pathlib import Path
from uuid import uuid4

import pytest
from fastapi.testclient import TestClient
from pytest_bdd import given, scenario, then, when
from sqlalchemy import text
from sqlalchemy.orm import Session

from app.auth.accounts import create_account
from app.auth.schemas import AccountCreationInput
from app.database import get_db
from app.main import app
from app.models.user import AccountType

FEATURE_FILE = (
    Path(__file__).resolve().parents[3]
    / "features"
    / "campusconnect_scenarios.feature"
)

_CLEANUP_TABLES = (
    "interview_notices",
    "interview_cancellations",
    "interview_selections",
    "interview_days",
    "club_head_requests",
    "club_lifecycle_notices",
    "club_lifecycle_audits",
    "membership_applications",
    "club_requests",
    "event_reservations",
    "events",
    "club_administrators",
    "clubs",
    "auth_sessions",
    "users",
)


@pytest.fixture
def e2e_client(migrated_engine, monkeypatch):
    """TestClient backed by the disposable PostgreSQL schema with full FK cleanup."""
    monkeypatch.setenv(
        "JWT_SECRET_KEY",
        "only-for-tests-cross-workflow-bdd-0123456789-abcdef",
    )

    def isolated_session():
        with Session(migrated_engine) as session:
            yield session

    previous = app.dependency_overrides.get(get_db)
    app.dependency_overrides[get_db] = isolated_session
    try:
        with TestClient(app) as client:
            yield client
    finally:
        if previous is None:
            app.dependency_overrides.pop(get_db, None)
        else:
            app.dependency_overrides[get_db] = previous
        with migrated_engine.begin() as connection:
            for table in _CLEANUP_TABLES:
                connection.execute(text(f"DELETE FROM {table}"))


def _register_and_login(client: TestClient, label: str) -> tuple[str, dict[str, str]]:
    suffix = uuid4().hex[:10]
    email = f"{label}-{suffix}@example.edu"
    password = f"CrossFlow#{suffix}!"
    university_id = f"CF-{label.upper()}-{suffix}"
    reg = client.post(
        "/api/v1/auth/register",
        json={
            "full_name": f"Student {label}",
            "email": email,
            "university_id": university_id,
            "password": password,
            "confirm_password": password,
        },
    )
    assert reg.status_code == 201, reg.text
    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 200, login.text
    return reg.json()["id"], {"Authorization": f"Bearer {login.json()['access_token']}"}


def _provision_and_login_affairs(
    client: TestClient, engine
) -> dict[str, str]:
    suffix = uuid4().hex[:8]
    email = f"affairs-{suffix}@example.edu"
    password = f"AffairsCross#{suffix}!"
    with Session(engine) as db:
        create_account(
            db,
            AccountCreationInput(
                full_name="Cross Workflow Affairs",
                email=email,
                university_id=f"SA-{suffix}",
                password=password,
                confirm_password=password,
            ),
            AccountType.STUDENT_AFFAIRS,
        )
    login = client.post(
        "/api/v1/auth/login",
        json={"email": email, "password": password},
    )
    assert login.status_code == 200, login.text
    return {"Authorization": f"Bearer {login.json()['access_token']}"}


def _create_approved_club_via_api(
    client: TestClient,
    creator_headers: dict[str, str],
    affairs_headers: dict[str, str],
    name: str,
) -> str:
    req = client.post(
        "/api/v1/me/club-requests",
        headers=creator_headers,
        json={
            "name": name,
            "description": f"Cross-workflow club {name}",
            "category": "Tech",
        },
    )
    assert req.status_code == 201, req.text
    request_id = req.json()["id"]
    dec = client.post(
        f"/api/v1/student-affairs/club-requests/{request_id}/decision",
        headers=affairs_headers,
        json={"decision": "approve"},
    )
    assert dec.status_code == 200, dec.text
    return dec.json()["club_id"]


def _publish_one_seat_event_via_api(
    client: TestClient,
    club_id: str,
    admin_headers: dict[str, str],
    affairs_headers: dict[str, str],
    title: str,
) -> str:
    starts_at = (datetime.now(timezone.utc) + timedelta(days=5)).isoformat()
    draft = client.post(
        f"/api/v1/clubs/{club_id}/events",
        headers=admin_headers,
        json={
            "title": title,
            "description": "Cross-workflow integration test event",
            "venue": "Auditorium A",
            "starts_at": starts_at,
            "seat_capacity": 1,
        },
    )
    assert draft.status_code == 201, draft.text
    event_id = draft.json()["id"]
    sub = client.post(
        f"/api/v1/clubs/{club_id}/events/{event_id}/submit",
        headers=admin_headers,
    )
    assert sub.status_code == 200, sub.text
    rev = client.post(
        f"/api/v1/student-affairs/events/{event_id}/review",
        headers=affairs_headers,
        json={"decision": "approve"},
    )
    assert rev.status_code == 200, rev.text
    assert rev.json()["is_published"] is True
    return event_id


@scenario(
    str(FEATURE_FILE),
    "Approve a club, run a waitlist, and archive it",
)
def test_e2e_onboarding_club_event_waitlist_and_archival_cascade():
    pass


@given("Student Affairs and new student accounts exist")
def setup_actors(e2e_client, migrated_engine, bdd_context):
    bdd_context["affairs"] = _provision_and_login_affairs(e2e_client, migrated_engine)
    _, bdd_context["creator"] = _register_and_login(e2e_client, "creator")
    _, bdd_context["student_b"] = _register_and_login(e2e_client, "b")
    _, bdd_context["student_c"] = _register_and_login(e2e_client, "c")


@when("a student requests a club and Student Affairs approves it")
def creator_requests_and_affairs_approves_club(e2e_client, bdd_context):
    club_id = _create_approved_club_via_api(
        e2e_client,
        bdd_context["creator"],
        bdd_context["affairs"],
        f"E2E Robotics {uuid4().hex[:6]}",
    )
    bdd_context["club_id"] = club_id
    managed = e2e_client.get(
        "/api/v1/auth/club-admin/clubs", headers=bdd_context["creator"]
    )
    assert managed.status_code == 200, managed.text
    assert [c["id"] for c in managed.json()["clubs"]] == [club_id]


@when("the Club Admin submits a one-seat event and Student Affairs approves it")
def admin_creates_submits_affairs_approves_event(e2e_client, bdd_context):
    bdd_context["event_id"] = _publish_one_seat_event_via_api(
        e2e_client,
        bdd_context["club_id"],
        bdd_context["creator"],
        bdd_context["affairs"],
        "E2E Single Seat Summit",
    )


@when("two students reserve the event and the confirmed student cancels")
def two_students_reserve_and_first_cancels(e2e_client, bdd_context):
    event_id = bdd_context["event_id"]
    club_id = bdd_context["club_id"]

    # Verify Student B discovers the published event through public club details.
    details = e2e_client.get(
        f"/api/v1/clubs/{club_id}", headers=bdd_context["student_b"]
    )
    assert details.status_code == 200
    assert [e["id"] for e in details.json()["events"]] == [event_id]

    r_b = e2e_client.post(
        f"/api/v1/events/{event_id}/reservations", headers=bdd_context["student_b"]
    )
    assert r_b.status_code == 201, r_b.text
    assert r_b.json()["status"] == "confirmed"

    r_c = e2e_client.post(
        f"/api/v1/events/{event_id}/reservations", headers=bdd_context["student_c"]
    )
    assert r_c.status_code == 201, r_c.text
    assert r_c.json()["status"] == "waitlisted"
    assert r_c.json()["waitlist_position"] == 1

    cancel_b = e2e_client.delete(
        f"/api/v1/events/{event_id}/reservations", headers=bdd_context["student_b"]
    )
    assert cancel_b.status_code == 204


@then("the waiting student is confirmed in My Reservations")
def verify_promoted_in_my_reservations(e2e_client, bdd_context):
    mine_c = e2e_client.get(
        "/api/v1/me/reservations", headers=bdd_context["student_c"]
    )
    assert mine_c.status_code == 200
    entry = mine_c.json()["reservations"][0]
    assert entry["event_id"] == bdd_context["event_id"]
    assert entry["status"] == "confirmed"
    assert entry["waitlist_position"] is None


@when("Student Affairs archives the club")
def affairs_archives_club(e2e_client, bdd_context):
    club_id = bdd_context["club_id"]
    affairs = bdd_context["affairs"]

    preview = e2e_client.post(
        f"/api/v1/student-affairs/clubs/{club_id}/archive-preview",
        headers=affairs,
    )
    assert preview.status_code == 200, preview.text
    token = preview.json()["preview_token"]
    assert "Student c" in preview.json()["affected_students"]

    archived = e2e_client.post(
        f"/api/v1/student-affairs/clubs/{club_id}/archive",
        headers=affairs,
        json={"reason": "Annual audit pause", "preview_token": token},
    )
    assert archived.status_code == 200, archived.text


@then("the club is hidden and its active reservation is cancelled")
def verify_archived_club_and_cancelled_reservation(e2e_client, bdd_context):
    club_id = bdd_context["club_id"]

    # Public discovery must hide the archived club immediately.
    browse = e2e_client.get("/api/v1/clubs", headers=bdd_context["student_c"])
    assert browse.status_code == 200
    assert all(c["id"] != club_id for c in browse.json()["clubs"])
    assert (
        e2e_client.get(
            f"/api/v1/clubs/{club_id}", headers=bdd_context["student_c"]
        ).status_code
        == 404
    )

    # Cancelled reservation remains visible to Student C.
    res_after_archive = e2e_client.get(
        "/api/v1/me/reservations", headers=bdd_context["student_c"]
    )
    assert res_after_archive.status_code == 200
    entry = res_after_archive.json()["reservations"][0]
    assert entry["status"] == "cancelled"
    assert entry["event"]["cancellation_reason"] == "Annual audit pause"


@then("the student sees a lifecycle notice")
def verify_lifecycle_notice(e2e_client, bdd_context):
    notices = e2e_client.get(
        "/api/v1/me/club-lifecycle-notices", headers=bdd_context["student_c"]
    )
    assert notices.status_code == 200
    assert len(notices.json()["notices"]) >= 1


@when("Student Affairs reactivates the club")
def affairs_reactivates_club(e2e_client, bdd_context):
    club_id = bdd_context["club_id"]
    affairs = bdd_context["affairs"]
    reactivated = e2e_client.post(
        f"/api/v1/student-affairs/clubs/{club_id}/reactivate",
        headers=affairs,
        json={"reason": "Audit completed"},
    )
    assert reactivated.status_code == 200, reactivated.text


@then("its old event stays closed")
def verify_old_event_stays_closed(e2e_client, bdd_context):
    club_id = bdd_context["club_id"]
    event_id = bdd_context["event_id"]

    # Club is visible again in discovery, but the cancelled old event must stay hidden & closed.
    details = e2e_client.get(
        f"/api/v1/clubs/{club_id}", headers=bdd_context["student_b"]
    )
    assert details.status_code == 200
    assert details.json()["events"] == []
    assert (
        e2e_client.post(
            f"/api/v1/events/{event_id}/reservations", headers=bdd_context["student_b"]
        ).status_code
        == 404
    )


@scenario(
    str(FEATURE_FILE),
    "Replace a Club Admin during interview booking",
)
def test_club_head_revocation_transfers_interview_ownership():
    pass


@given("an approved club and a pending interview-required membership application")
def setup_club_with_interview_required_application(
    e2e_client, migrated_engine, bdd_context
):
    affairs = _provision_and_login_affairs(e2e_client, migrated_engine)
    _, admin_a = _register_and_login(e2e_client, "admin_a")
    _, applicant = _register_and_login(e2e_client, "applicant")
    _, replacement = _register_and_login(e2e_client, "replacement")

    club_id = _create_approved_club_via_api(
        e2e_client, admin_a, affairs, f"Interview Transfer {uuid4().hex[:6]}"
    )
    app_res = e2e_client.post(
        f"/api/v1/clubs/{club_id}/applications", headers=applicant
    )
    assert app_res.status_code == 201, app_res.text
    app_id = app_res.json()["id"]

    rev = e2e_client.post(
        f"/api/v1/club-admin/clubs/{club_id}/applications/{app_id}/decision",
        headers=admin_a,
        json={"decision": "interview_required"},
    )
    assert rev.status_code == 200, rev.text

    bdd_context.update(
        {
            "affairs": affairs,
            "admin_a": admin_a,
            "applicant": applicant,
            "replacement": replacement,
            "club_id": club_id,
            "app_id": app_id,
        }
    )


@when("Student Affairs replaces the Club Admin with an approved Club Head")
def revoke_old_admin_and_approve_new_head(e2e_client, bdd_context):
    club_id = bdd_context["club_id"]
    affairs = bdd_context["affairs"]

    revoke = e2e_client.delete(
        f"/api/v1/auth/student-affairs/clubs/{club_id}/administrator",
        headers=affairs,
    )
    assert revoke.status_code == 204

    head_req = e2e_client.post(
        f"/api/v1/clubs/{club_id}/head-requests", headers=bdd_context["replacement"]
    )
    assert head_req.status_code == 201, head_req.text
    req_id = head_req.json()["id"]

    approve = e2e_client.post(
        f"/api/v1/student-affairs/club-head-requests/{req_id}/decision",
        headers=affairs,
        json={"decision": "approve"},
    )
    assert approve.status_code == 200, approve.text


@then("the former admin is blocked and the new admin sees the confirmed interview")
def verify_revoked_admin_and_new_head_interview_flow(e2e_client, bdd_context):
    club_id = bdd_context["club_id"]
    app_id = bdd_context["app_id"]
    admin_a = bdd_context["admin_a"]
    replacement = bdd_context["replacement"]
    applicant = bdd_context["applicant"]

    assert (
        e2e_client.get("/api/v1/auth/club-admin/clubs", headers=admin_a).status_code
        == 403
    )
    assert (
        e2e_client.get(
            f"/api/v1/club-admin/clubs/{club_id}/applications", headers=admin_a
        ).status_code
        == 404
    )

    future_day = (datetime.now(timezone.utc).date() + timedelta(days=3)).isoformat()
    day_res = e2e_client.put(
        f"/api/v1/club-admin/clubs/{club_id}/interview-days/by-date/{future_day}",
        headers=replacement,
        json={
            "capacity": 2,
            "duration_minutes": 20,
            "periods": [{"start_minute": 600, "end_minute": 640}],
        },
    )
    assert day_res.status_code == 200, day_res.text
    day_id = day_res.json()["id"]

    available = e2e_client.get(
        f"/api/v1/me/applications/{app_id}/interview", headers=applicant
    )
    assert available.status_code == 200, available.text
    available_day = next(
        day for day in available.json()["days"] if day["id"] == day_id
    )
    selected_slot = next(
        slot for slot in available_day["slots"] if slot["status"] == "available"
    )
    select = e2e_client.put(
        f"/api/v1/me/applications/{app_id}/interview",
        headers=applicant,
        json={"day_id": day_id, "starts_at": selected_slot["starts_at"]},
    )
    assert select.status_code == 200, select.text

    sched = e2e_client.get(
        f"/api/v1/club-admin/clubs/{club_id}/interview-days/{day_id}/schedule",
        headers=replacement,
    )
    assert sched.status_code == 200, sched.text
    slot = sched.json()["slots"][0]
    assert slot["status"] == "confirmed"
    assert datetime.fromisoformat(
        slot["starts_at"]
    ) == datetime.fromisoformat(selected_slot["starts_at"])

    appts = e2e_client.get("/api/v1/me/interview-appointments", headers=applicant)
    assert appts.status_code == 200
    assert appts.json()["appointments"][0]["status"] == "confirmed"


@scenario(
    str(FEATURE_FILE),
    "Skip an inactive student in the waitlist",
)
def test_deactivated_waitlisted_student_skipped_on_promotion():
    pass


@given("a published one-seat event with one confirmed student and two waiting students")
def setup_event_with_two_waitlisted_students(
    e2e_client, migrated_engine, bdd_context
):
    affairs = _provision_and_login_affairs(e2e_client, migrated_engine)
    _, admin = _register_and_login(e2e_client, "wl_admin")
    _, s1_headers = _register_and_login(e2e_client, "wl_1")
    s2_id, s2_headers = _register_and_login(e2e_client, "wl_2")
    _, s3_headers = _register_and_login(e2e_client, "wl_3")

    club_id = _create_approved_club_via_api(
        e2e_client, admin, affairs, f"Waitlist Skip {uuid4().hex[:6]}"
    )
    event_id = _publish_one_seat_event_via_api(
        e2e_client, club_id, admin, affairs, "Waitlist Skip Event"
    )

    r1 = e2e_client.post(f"/api/v1/events/{event_id}/reservations", headers=s1_headers)
    r2 = e2e_client.post(f"/api/v1/events/{event_id}/reservations", headers=s2_headers)
    r3 = e2e_client.post(f"/api/v1/events/{event_id}/reservations", headers=s3_headers)
    assert r1.json()["status"] == "confirmed"
    assert r2.json()["waitlist_position"] == 1
    assert r3.json()["waitlist_position"] == 2

    bdd_context.update(
        {
            "event_id": event_id,
            "s1_headers": s1_headers,
            "s2_id": s2_id,
            "s2_headers": s2_headers,
            "s3_headers": s3_headers,
        }
    )


@when(
    "the first waiting student's account is deactivated and the confirmed student cancels"
)
def deactivate_first_waiter_and_cancel_confirmed(
    e2e_client, migrated_engine, bdd_context
):
    with migrated_engine.begin() as conn:
        conn.execute(
            text("UPDATE users SET is_active = false WHERE id = :uid"),
            {"uid": bdd_context["s2_id"]},
        )
    cancel = e2e_client.delete(
        f"/api/v1/events/{bdd_context['event_id']}/reservations",
        headers=bdd_context["s1_headers"],
    )
    assert cancel.status_code == 204


@then("the next active student is confirmed")
def verify_second_waiter_promoted_directly(e2e_client, bdd_context):
    mine_s3 = e2e_client.get(
        "/api/v1/me/reservations", headers=bdd_context["s3_headers"]
    )
    assert mine_s3.status_code == 200
    entry = mine_s3.json()["reservations"][0]
    assert entry["event_id"] == bdd_context["event_id"]
    assert entry["status"] == "confirmed"
    assert entry["waitlist_position"] is None
