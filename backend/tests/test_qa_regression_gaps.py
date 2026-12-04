from datetime import datetime, timedelta, timezone
import jwt
import pytest

from test_event_creation import (
    draft_client,
    draft_test_engine,
    grant_admin,
    scenario,
    synthetic_test_password_hash,
)
from test_event_reservations import (
    add_student,
    post_reservation,
    published_event,
    reservations_for,
)


def test_tampered_and_malformed_tokens_rejected_across_protected_routes(
    draft_client, scenario, published_event
):
    event_id = published_event["id"]
    club_id = scenario["ids"]["club"]
    valid_token = scenario["headers"]["student"]["Authorization"].split(" ", 1)[1]
    tampered_token = valid_token[:-4] + "xxxx"

    bad_headers_list = [
        {"Authorization": f"Bearer {tampered_token}"},
        {"Authorization": "Bearer not.a.valid.jwt"},
        {"Authorization": "Basic abcdef12345"},
        {"Authorization": "Bearer "},
    ]

    for bad_headers in bad_headers_list:
        res_reserve = post_reservation(draft_client, event_id, bad_headers)
        assert res_reserve.status_code == 401

        res_list = draft_client.get("/api/v1/student/reservations", headers=bad_headers)
        assert res_list.status_code == 401

        res_admin = draft_client.get(
            f"/api/v1/club-admin/clubs/{club_id}/interview-days",
            headers=bad_headers,
        )
        assert res_admin.status_code == 401


def test_cross_club_admin_cannot_manage_other_club_interviews(
    draft_client, draft_test_engine, scenario, synthetic_test_password_hash
):
    target_club_id = scenario["ids"]["club"]
    _, other_admin_headers = add_student(
        draft_client, draft_test_engine, synthetic_test_password_hash, "other-club-admin"
    )

    # Create a second club owned/administered by other_admin
    other_club_res = draft_client.post(
        "/api/v1/clubs",
        headers=other_admin_headers,
        json={"name": "Cross Isolation Club", "description": "Testing RBAC isolation"},
    )
    if other_club_res.status_code == 201:
        other_club_id = other_club_res.json()["id"]
        grant_admin(draft_test_engine, other_club_id, other_club_res.json().get("owner_id", scenario["ids"]["student"]))

    future_date = (datetime.now(timezone.utc).date() + timedelta(days=5)).isoformat()
    payload = {
        "capacity": 2,
        "duration_minutes": 15,
        "periods": [{"start_minute": 600, "end_minute": 630}],
    }

    unauthorized_put = draft_client.put(
        f"/api/v1/club-admin/clubs/{target_club_id}/interview-days/by-date/{future_date}",
        headers=other_admin_headers,
        json=payload,
    )
    assert unauthorized_put.status_code in (403, 404)


def test_student_can_rebook_after_cancelling_confirmed_reservation(
    draft_client, draft_test_engine, scenario, published_event
):
    event_id = published_event["id"]
    student_headers = scenario["headers"]["student"]

    first_booking = post_reservation(draft_client, event_id, student_headers)
    assert first_booking.status_code == 201
    reservation_id = first_booking.json()["id"]
    assert first_booking.json()["status"] == "confirmed"

    cancel_res = draft_client.delete(
        f"/api/v1/student/reservations/{reservation_id}",
        headers=student_headers,
    )
    assert cancel_res.status_code in (200, 204)

    rebook_res = post_reservation(draft_client, event_id, student_headers)
    assert rebook_res.status_code == 201
    assert rebook_res.json()["status"] == "confirmed"
    assert rebook_res.json()["waitlist_position"] is None


def test_chained_fifo_waitlist_promotions_preserve_exact_order(
    draft_client, draft_test_engine, scenario, published_event, synthetic_test_password_hash
):
    event_id = published_event["id"]
    # Set event capacity to 1 via DB or admin endpoint if capacity > 1
    from sqlalchemy import text
    with draft_test_engine.begin() as conn:
        conn.execute(
            text("UPDATE events SET capacity = 1 WHERE id = :eid"),
            {"eid": event_id},
        )

    s1_headers = scenario["headers"]["student"]
    _, s2_headers = add_student(draft_client, draft_test_engine, synthetic_test_password_hash, "fifo-s2")
    _, s3_headers = add_student(draft_client, draft_test_engine, synthetic_test_password_hash, "fifo-s3")
    _, s4_headers = add_student(draft_client, draft_test_engine, synthetic_test_password_hash, "fifo-s4")

    r1 = post_reservation(draft_client, event_id, s1_headers).json()
    r2 = post_reservation(draft_client, event_id, s2_headers).json()
    r3 = post_reservation(draft_client, event_id, s3_headers).json()
    r4 = post_reservation(draft_client, event_id, s4_headers).json()

    assert r1["status"] == "confirmed"
    assert r2["status"] == "waitlisted" and r2["waitlist_position"] == 1
    assert r3["status"] == "waitlisted" and r3["waitlist_position"] == 2
    assert r4["status"] == "waitlisted" and r4["waitlist_position"] == 3

    # Cancel first confirmed attendee -> s2 must be promoted
    del1 = draft_client.delete(f"/api/v1/student/reservations/{r1['id']}", headers=s1_headers)
    assert del1.status_code in (200, 204)

    # Cancel newly promoted s2 -> s3 must be promoted next
    del2 = draft_client.delete(f"/api/v1/student/reservations/{r2['id']}", headers=s2_headers)
    assert del2.status_code in (200, 204)

    s3_list = draft_client.get("/api/v1/student/reservations", headers=s3_headers).json()
    s3_entry = next(item for item in s3_list if item["id"] == r3["id"])
    assert s3_entry["status"] == "confirmed"
    assert s3_entry["waitlist_position"] is None

    s4_list = draft_client.get("/api/v1/student/reservations", headers=s4_headers).json()
    s4_entry = next(item for item in s4_list if item["id"] == r4["id"])
    assert s4_entry["status"] == "waitlisted"
    assert s4_entry["waitlist_position"] == 1


def test_interview_past_date_and_duplicate_application_rejected(
    draft_client, draft_test_engine, scenario
):
    club_id = scenario["ids"]["club"]
    owner_headers = scenario["headers"]["owner"]
    student_headers = scenario["headers"]["student"]
    grant_admin(draft_test_engine, club_id, scenario["ids"]["owner"])

    past_date = (datetime.now(timezone.utc).date() - timedelta(days=2)).isoformat()
    past_res = draft_client.put(
        f"/api/v1/club-admin/clubs/{club_id}/interview-days/by-date/{past_date}",
        headers=owner_headers,
        json={
            "capacity": 1,
            "duration_minutes": 20,
            "periods": [{"start_minute": 540, "end_minute": 560}],
        },
    )
    assert past_res.status_code in (400, 422)

    app1 = draft_client.post(f"/api/v1/clubs/{club_id}/applications", headers=student_headers)
    assert app1.status_code == 201

    app2 = draft_client.post(f"/api/v1/clubs/{club_id}/applications", headers=student_headers)
    assert app2.status_code == 409
