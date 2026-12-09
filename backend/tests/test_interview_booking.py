from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, time, timedelta, timezone
from itertools import pairwise
from threading import Barrier

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from test_event_creation import (
    draft_client,  # noqa: F401 - re-export the fixture from its defining module
    draft_test_engine,  # noqa: F401 - re-export the fixture from its defining module
    grant_admin,
    scenario,  # noqa: F401 - re-export the fixture from its defining module
    synthetic_test_password_hash,  # noqa: F401 - re-export the fixture from its defining module
)
from test_event_reservations import add_student

from app.main import app


def eligible(client, club, admin, owner, student):
    created = client.post(f"/api/v1/clubs/{club}/applications", headers=student)
    assert created.status_code == 201, created.text
    application_id = created.json()["id"]
    path = f"/api/v1/me/applications/{application_id}/interview"
    reviewed = client.post(
        f"{admin}/applications/{application_id}/decision",
        headers=owner,
        json={"decision": "interview_required"},
    )
    assert reviewed.status_code == 200, reviewed.text
    return application_id, path


def setup_day(
    client, admin, owner, day, start, end, duration, break_minutes=5, **extra
):
    payload = {
        "start_minute": start,
        "end_minute": end,
        "duration_minutes": duration,
        "break_minutes": break_minutes,
        **extra,
    }
    result = client.put(
        f"{admin}/interview-days/by-date/{day}", headers=owner, json=payload
    )
    assert result.status_code == 200, result.text
    return result.json()


def instant(day: date, minute: int) -> datetime:
    return datetime.combine(day, time(minute // 60, minute % 60), timezone.utc)


def book(client, path, headers, day_id, day, minute):
    return client.put(
        path,
        headers=headers,
        json={"day_id": day_id, "starts_at": instant(day, minute).isoformat()},
    )


def test_multiple_days_generated_capacity_direct_booking_and_calendar(
    draft_client, draft_test_engine, scenario, synthetic_test_password_hash
):
    client = draft_client
    club = scenario["ids"]["club"]
    owner = scenario["headers"]["owner"]
    student_a = scenario["headers"]["student"]
    grant_admin(draft_test_engine, club, scenario["ids"]["owner"])
    admin = f"/api/v1/club-admin/clubs/{club}"
    student_b_id, student_b = add_student(
        client, draft_test_engine, synthetic_test_password_hash, "booking-second"
    )
    assert student_b_id != scenario["ids"]["student"]
    app_a, path_a = eligible(client, club, admin, owner, student_a)
    app_b, path_b = eligible(client, club, admin, owner, student_b)
    assert client.get(path_a, headers=student_b).status_code == 404
    _, pending_student = add_student(
        client, draft_test_engine, synthetic_test_password_hash, "booking-pending"
    )
    pending_application = client.post(
        f"/api/v1/clubs/{club}/applications", headers=pending_student
    )
    assert pending_application.status_code == 201
    pending_path = (
        f"/api/v1/me/applications/{pending_application.json()['id']}/interview"
    )
    day_date = datetime.now(timezone.utc).date() + timedelta(days=2)
    day = setup_day(client, admin, owner, day_date, 660, 780, 15, 5, capacity=999)
    second_day = setup_day(
        client, admin, owner, day_date + timedelta(days=1), 600, 630, 10, 5
    )
    assert book(client, path_a, student_b, day["id"], day_date, 700).status_code == 404
    assert (
        book(
            client, pending_path, pending_student, day["id"], day_date, 700
        ).status_code
        == 409
    )
    assert day["capacity"] == 6
    assert day["available"] == 6
    assert second_day["capacity"] == 2

    initial = client.get(path_a, headers=student_a)
    assert initial.status_code == 200, initial.text
    state = initial.json()
    assert [item["id"] for item in state["days"]] == [day["id"], second_day["id"]]
    assert len(state["days"][0]["slots"]) == 6
    assert [item["status"] for item in state["days"][0]["slots"]] == ["available"] * 6
    assert [
        datetime.fromisoformat(item["starts_at"])
        .astimezone(timezone.utc)
        .strftime("%H:%M")
        for item in state["days"][0]["slots"]
    ] == ["11:00", "11:20", "11:40", "12:00", "12:20", "12:40"]
    assert datetime.fromisoformat(state["days"][0]["slots"][-1]["ends_at"]) == instant(
        day_date, 775
    )
    for previous, following in pairwise(state["days"][0]["slots"]):
        assert datetime.fromisoformat(following["starts_at"]) >= (
            datetime.fromisoformat(previous["ends_at"]) + timedelta(minutes=5)
        )

    booked_a = book(client, path_a, student_a, day["id"], day_date, 660)
    assert booked_a.status_code == 200, booked_a.text
    assert booked_a.json()["status"] == "confirmed"
    assert datetime.fromisoformat(booked_a.json()["starts_at"]) == instant(
        day_date, 660
    )
    assert book(client, path_a, student_a, day["id"], day_date, 660).status_code == 200

    other_state = client.get(path_b, headers=student_b).json()
    first_slot = other_state["days"][0]["slots"][0]
    assert first_slot["status"] == "booked" and first_slot["available"] is False
    conflict = book(client, path_b, student_b, day["id"], day_date, 660)
    assert conflict.status_code == 409
    assert "no longer available" in conflict.json()["detail"].lower()
    refreshed = client.get(path_b, headers=student_b).json()["days"][0]["slots"]
    assert refreshed[0]["status"] == "booked"
    assert refreshed[1]["status"] == "available"
    booked_b = book(client, path_b, student_b, day["id"], day_date, 680)
    assert booked_b.status_code == 200, booked_b.text
    assert book(client, path_a, student_a, day["id"], day_date, 700).status_code == 409

    days = client.get(f"{admin}/interview-days", headers=owner).json()["days"]
    assert days[0]["capacity"] == 6
    assert days[0]["selected"] == 2
    assert days[0]["available"] == 4
    schedule_path = f"{admin}/interview-days/{day['id']}/schedule"
    schedule = client.get(schedule_path, headers=owner)
    assert schedule.status_code == 200, schedule.text
    assert [row["applicant_name"] for row in schedule.json()["slots"]] == [
        "Synthetic Regular Student",
        "Additional Student booking-second",
    ]
    assert [row["status"] for row in schedule.json()["slots"]] == [
        "confirmed",
        "confirmed",
    ]
    assert client.post(schedule_path, headers=owner, json={}).status_code == 405
    assert client.get(schedule_path, headers=student_b).status_code == 404

    calendar = client.get(
        "/api/v1/me/interview-appointments", headers=student_a
    ).json()["appointments"]
    assert len(calendar) == 1
    assert calendar[0]["status"] == "confirmed"
    assert datetime.fromisoformat(calendar[0]["starts_at"]) == instant(day_date, 660)
    notices = client.get("/api/v1/me/interview-notices", headers=student_a).json()[
        "notices"
    ]
    assert [notice["kind"] for notice in notices].count("confirmed") == 1
    persisted = client.get("/api/v1/me/notifications", headers=student_a).json()[
        "notifications"
    ]
    assert any(item["kind"] == "interview_appointment_published" for item in persisted)
    application_summary = client.get(
        "/api/v1/me/applications", headers=student_a
    ).json()["applications"]
    row = next(item for item in application_summary if item["id"] == app_a)
    assert row["interview_booking"]["status"] == "confirmed"
    assert datetime.fromisoformat(row["interview_booking"]["starts_at"]) == instant(
        day_date, 660
    )
    assert app_b != app_a


def test_duration_break_window_bounds_and_confirmed_time_protection(
    draft_client, draft_test_engine, scenario
):
    client = draft_client
    club = scenario["ids"]["club"]
    owner = scenario["headers"]["owner"]
    student = scenario["headers"]["student"]
    grant_admin(draft_test_engine, club, scenario["ids"]["owner"])
    admin = f"/api/v1/club-admin/clubs/{club}"
    day_date = datetime.now(timezone.utc).date() + timedelta(days=2)
    setup = {
        "duration_minutes": 15,
        "break_minutes": 5,
        "periods": [
            {"start_minute": 540, "end_minute": 580},
            {"start_minute": 600, "end_minute": 640},
        ],
    }
    result = client.put(
        f"{admin}/interview-days/by-date/{day_date}", headers=owner, json=setup
    )
    assert result.status_code == 200, result.text
    day = result.json()
    assert day["capacity"] == 4
    app_id, path = eligible(client, club, admin, owner, student)
    first = book(client, path, student, day["id"], day_date, 540)
    assert first.status_code == 200, first.text
    assert first.json()["ends_at"] == instant(day_date, 555).isoformat()

    moved = {**setup, "periods": [{"start_minute": 560, "end_minute": 640}]}
    rejected = client.put(
        f"{admin}/interview-days/by-date/{day_date}", headers=owner, json=moved
    )
    assert rejected.status_code == 409
    larger_break = {
        **setup,
        "break_minutes": 30,
        "periods": [
            {"start_minute": 540, "end_minute": 580},
            {"start_minute": 600, "end_minute": 640},
        ],
    }
    assert (
        client.put(
            f"{admin}/interview-days/by-date/{day_date}",
            headers=owner,
            json=larger_break,
        ).status_code
        == 200
    )
    for invalid in (
        {**setup, "duration_minutes": 0},
        {**setup, "break_minutes": 121},
        {**setup, "start_minute": 600, "end_minute": 540},
        {**setup, "capacity": -1},
    ):
        response = client.put(
            f"{admin}/interview-days/by-date/{day_date + timedelta(days=1)}",
            headers=owner,
            json=invalid,
        )
        assert response.status_code == 422
    booking = client.get(path, headers=student).json()["booking"]
    assert booking["day_id"] == day["id"]
    applications = client.get("/api/v1/me/applications", headers=student).json()[
        "applications"
    ]
    row = next(item for item in applications if item["id"] == app_id)
    assert row["interview_booking"]["status"] == "confirmed"


def test_simultaneous_booking_has_one_winner_and_database_unique_index(
    draft_client, draft_test_engine, scenario, synthetic_test_password_hash
):
    client = draft_client
    club = scenario["ids"]["club"]
    owner = scenario["headers"]["owner"]
    first = scenario["headers"]["student"]
    grant_admin(draft_test_engine, club, scenario["ids"]["owner"])
    second_id, second = add_student(
        client, draft_test_engine, synthetic_test_password_hash, "booking-race"
    )
    admin = f"/api/v1/club-admin/clubs/{club}"
    app_a, path_a = eligible(client, club, admin, owner, first)
    app_b, path_b = eligible(client, club, admin, owner, second)
    day_date = datetime.now(timezone.utc).date() + timedelta(days=3)
    day = setup_day(client, admin, owner, day_date, 540, 560, 20, 0)
    barrier = Barrier(2, timeout=10)

    def attempt(path, headers):
        with TestClient(app) as api:
            barrier.wait()
            return book(api, path, headers, day["id"], day_date, 540)

    with ThreadPoolExecutor(max_workers=2) as pool:
        responses = list(
            pool.map(lambda pair: attempt(*pair), [(path_a, first), (path_b, second)])
        )
    assert sorted(item.status_code for item in responses) == [200, 409]
    winner = app_a if responses[0].status_code == 200 else app_b
    loser = app_b if winner == app_a else app_a
    winning_start = instant(day_date, 540)

    with pytest.raises(IntegrityError), draft_test_engine.begin() as connection:
        connection.execute(
            text("""
                    INSERT INTO interview_selections
                        (application_id, day_id, starts_at, ends_at, published_at)
                    VALUES (:application_id, :day_id, :starts_at, :ends_at, now())
                """),
            {
                "application_id": loser,
                "day_id": day["id"],
                "starts_at": winning_start,
                "ends_at": instant(day_date, 560),
            },
        )
    with draft_test_engine.connect() as connection:
        assert (
            connection.scalar(
                text(
                    "SELECT count(*) FROM interview_selections WHERE day_id=:day_id AND released_at IS NULL"
                ),
                {"day_id": day["id"]},
            )
            == 1
        )
    assert (
        client.get(f"{admin}/interview-days", headers=owner).json()["days"][0][
            "available"
        ]
        == 0
    )
    assert second_id != scenario["ids"]["student"]
