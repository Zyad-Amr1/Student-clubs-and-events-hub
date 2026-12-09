from concurrent.futures import ThreadPoolExecutor
from datetime import date, datetime, time, timedelta, timezone
from threading import Barrier

from fastapi.testclient import TestClient
from sqlalchemy import text
from test_event_creation import (
    draft_client,  # noqa: F401 - re-export the fixture from its defining module
    draft_test_engine,  # noqa: F401 - re-export the fixture from its defining module
    grant_admin,
    scenario,  # noqa: F401 - re-export the fixture from its defining module
    synthetic_test_password_hash,  # noqa: F401 - re-export the fixture from its defining module
)
from test_event_reservations import add_student

from app.clubs import interview_router
from app.main import app


def setup_club(engine, scenario):
    club = scenario["ids"]["club"]
    grant_admin(engine, club, scenario["ids"]["owner"])
    return club, f"/api/v1/club-admin/clubs/{club}", scenario["headers"]["owner"]


def eligible(client, club, admin, owner, student):
    created = client.post(f"/api/v1/clubs/{club}/applications", headers=student)
    assert created.status_code == 201, created.text
    app_id = created.json()["id"]
    path = f"/api/v1/me/applications/{app_id}/interview"
    reviewed = client.post(
        f"{admin}/applications/{app_id}/decision",
        headers=owner,
        json={"decision": "interview_required"},
    )
    assert reviewed.status_code == 200, reviewed.text
    return path


def setup_day(client, admin, owner, day, periods):
    payload = {
        "duration_minutes": 20,
        "break_minutes": 0,
        "periods": [
            {"start_minute": start, "end_minute": end} for start, end in periods
        ],
    }
    result = client.put(
        f"{admin}/interview-days/by-date/{day}", headers=owner, json=payload
    )
    assert result.status_code == 200, result.text
    return result.json()["id"]


def instant(day: date, minute: int) -> datetime:
    return datetime.combine(day, time.min, timezone.utc) + timedelta(minutes=minute)


def book(client, path, student, day_id, day, minute):
    return client.put(
        path,
        headers=student,
        json={
            "day_id": day_id,
            "starts_at": instant(day, minute).isoformat(),
        },
    )


def test_local_day_window_crossing_utc_midnight_keeps_future_slots_bookable(
    draft_client, draft_test_engine, scenario, monkeypatch
):
    client = draft_client
    club, admin, owner = setup_club(draft_test_engine, scenario)
    student = scenario["headers"]["student"]
    path = eligible(client, club, admin, owner, student)
    day_date = datetime.now(timezone.utc).date() + timedelta(days=2)
    setup = client.put(
        f"{admin}/interview-days/by-date/{day_date}",
        headers=owner,
        json={
            "start_minute": 1380,
            "end_minute": 1500,
            "duration_minutes": 20,
            "break_minutes": 5,
        },
    )
    assert setup.status_code == 200, setup.text
    day = setup.json()
    assert day["capacity"] == 5
    assert day["available"] == 5

    now = instant(day_date + timedelta(days=1), 20)
    monkeypatch.setattr(interview_router, "utcnow", lambda: now)
    view = client.get(path, headers=student)
    assert view.status_code == 200, view.text
    student_day = view.json()["days"][0]
    assert student_day["id"] == day["id"]
    assert [slot["status"] for slot in student_day["slots"]] == [
        "expired",
        "expired",
        "expired",
        "expired",
        "available",
    ]
    booked = book(client, path, student, day["id"], day_date, 1480)
    assert booked.status_code == 200, booked.text
    assert datetime.fromisoformat(booked.json()["starts_at"]) == instant(day_date, 1480)


def preview(client, day_path, owner, target):
    response = client.post(
        f"{day_path}/cancellation-preview", headers=owner, json=target
    )
    assert response.status_code == 200, response.text
    return response.json()


def test_expired_and_past_slots_persistent_notices_calendar_and_attendance(
    draft_client,
    draft_test_engine,
    scenario,
    synthetic_test_password_hash,
    monkeypatch,
):
    client = draft_client
    club, admin, owner = setup_club(draft_test_engine, scenario)
    first = scenario["headers"]["student"]
    _, second = add_student(
        client, draft_test_engine, synthetic_test_password_hash, "attendance-second"
    )
    _, third = add_student(
        client, draft_test_engine, synthetic_test_password_hash, "attendance-third"
    )
    path_a = eligible(client, club, admin, owner, first)
    path_b = eligible(client, club, admin, owner, second)
    path_c = eligible(client, club, admin, owner, third)
    day_date = datetime.now(timezone.utc).date() + timedelta(days=2)
    day = setup_day(client, admin, owner, day_date, [(540, 600)])
    day_path = f"{admin}/interview-days/{day}"

    available_notifications = client.get(
        "/api/v1/me/notifications", headers=first
    ).json()["notifications"]
    assert {item["kind"] for item in available_notifications} == {
        "interview_required",
        "interview_day_available",
    }
    assert (
        client.get("/api/v1/me/notifications", headers=owner).json()["notifications"]
        == []
    )
    assert book(client, path_a, first, day, day_date, 540).status_code == 200
    assert book(client, path_b, second, day, day_date, 560).status_code == 200
    schedule = client.get(f"{day_path}/schedule", headers=owner).json()["slots"]
    assert [row["status"] for row in schedule] == ["confirmed", "confirmed"]
    assert [datetime.fromisoformat(row["starts_at"]) for row in schedule] == [
        instant(day_date, 540),
        instant(day_date, 560),
    ]

    admin_apps = client.get(f"{admin}/applications", headers=owner).json()[
        "applications"
    ]
    first_row = next(row for row in admin_apps if row["id"] == path_a.split("/")[-2])
    assert first_row["interview_booking"]["status"] == "confirmed"
    assert first_row["interview_booking"]["day_id"] == day
    assert datetime.fromisoformat(
        first_row["interview_booking"]["starts_at"]
    ) == instant(day_date, 540)
    notices = client.get("/api/v1/me/interview-notices", headers=first).json()[
        "notices"
    ]
    assert [item["kind"] for item in notices].count("day_posted") == 1
    assert [item["kind"] for item in notices].count("confirmed") == 1

    now = instant(day_date, 541)
    monkeypatch.setattr(interview_router, "utcnow", lambda: now)
    student_view = client.get(path_c, headers=third).json()
    assert student_view["days"][0]["slots"][0]["status"] == "expired"
    assert student_view["days"][0]["slots"][1]["status"] == "booked"
    assert book(client, path_c, third, day, day_date, 540).status_code == 409
    assert client.get(path_a, headers=first).json()["booking"]["status"] == "confirmed"
    assert datetime.fromisoformat(
        client.get("/api/v1/me/interview-appointments", headers=first).json()[
            "appointments"
        ][0]["starts_at"]
    ) == instant(day_date, 540)

    now = instant(day_date + timedelta(days=1), 0)
    monkeypatch.setattr(interview_router, "utcnow", lambda: now)
    ended = client.get(path_c, headers=third).json()
    assert len(ended["days"]) == 1
    assert {slot["status"] for slot in ended["days"][0]["slots"]} == {"expired"}
    conflict = book(client, path_c, third, day, day_date, 580)
    assert conflict.status_code == 409
    assert "ended" in conflict.json()["detail"].lower()
    first_expired = client.get(path_a, headers=first).json()["days"]
    assert len(first_expired) == 1
    assert {slot["status"] for slot in first_expired[0]["slots"]} == {"expired"}

    now = instant(day_date + timedelta(days=1), 10 * 60)
    monkeypatch.setattr(interview_router, "utcnow", lambda: now)
    for row, attendance in zip(schedule, ("attended", "no_show"), strict=True):
        now = datetime.fromisoformat(row["ends_at"])
        monkeypatch.setattr(interview_router, "utcnow", lambda now=now: now)
        endpoint = f"{day_path}/appointments/{row['selection_id']}/attendance"
        response = client.put(endpoint, headers=owner, json={"status": attendance})
        assert response.status_code == 204, response.text
    assert client.get(path_a, headers=first).json()["booking"]["status"] == "attended"
    assert client.get(path_b, headers=second).json()["booking"]["status"] == "no_show"
    assert (
        client.get("/api/v1/me/memberships", headers=first).json()["applications"] == []
    )
    historical = client.get(f"{day_path}/schedule", headers=owner).json()["slots"]
    assert [item["status"] for item in historical] == ["attended", "no_show"]
    assert [datetime.fromisoformat(item["starts_at"]) for item in historical] == [
        instant(day_date, 540),
        instant(day_date, 560),
    ]
    with draft_test_engine.connect() as connection:
        assert (
            connection.scalar(
                text(
                    "SELECT count(*) FROM interview_selections WHERE expired_at IS NOT NULL"
                )
            )
            == 0
        )


def test_cancellation_scopes_audit_and_booking_race(
    draft_client, draft_test_engine, scenario, synthetic_test_password_hash
):
    client = draft_client
    club, admin, owner = setup_club(draft_test_engine, scenario)
    first = scenario["headers"]["student"]
    _, second = add_student(
        client, draft_test_engine, synthetic_test_password_hash, "cancel-second"
    )
    _, third = add_student(
        client, draft_test_engine, synthetic_test_password_hash, "cancel-third"
    )
    paths = [
        eligible(client, club, admin, owner, headers)
        for headers in (first, second, third)
    ]
    day_date = datetime.now(timezone.utc).date() + timedelta(days=2)
    day = setup_day(client, admin, owner, day_date, [(540, 560), (600, 620)])
    day_path = f"{admin}/interview-days/{day}"
    first_booking = book(client, paths[0], first, day, day_date, 540)
    second_booking = book(client, paths[1], second, day, day_date, 600)
    assert first_booking.status_code == second_booking.status_code == 200
    appointments = client.get(f"{day_path}/schedule", headers=owner).json()["slots"]
    assert len(appointments) == 2

    def cancel(target, token, reason="Campus closure"):
        return client.post(
            f"{day_path}/cancel",
            headers=owner,
            json={"target": target, "preview_token": token, "reason": reason},
        )

    period = {"scope": "period", "period": {"start_minute": 540, "end_minute": 560}}
    impact = preview(client, day_path, owner, period)
    assert len(impact["affected"]) == 1
    assert cancel(period, impact["preview_token"], "  ").status_code == 422
    assert cancel(period, impact["preview_token"]).json() == {"cancelled_count": 1}
    calendar = client.get("/api/v1/me/interview-appointments", headers=first).json()[
        "appointments"
    ]
    assert calendar[0]["status"] == "cancelled"
    assert calendar[0]["cancellation_reason"] == "Campus closure"
    assert datetime.fromisoformat(calendar[0]["starts_at"]) == instant(day_date, 540)
    attendance_url = (
        f"{day_path}/appointments/{appointments[0]['selection_id']}/attendance"
    )
    assert (
        client.put(
            attendance_url, headers=owner, json={"status": "no_show"}
        ).status_code
        == 409
    )

    target = {"scope": "appointment", "selection_id": appointments[1]["selection_id"]}
    impact = preview(client, day_path, owner, target)
    assert cancel(target, impact["preview_token"]).json() == {"cancelled_count": 1}
    assert cancel(target, impact["preview_token"]).status_code == 409

    all_day = {"scope": "day"}
    token = preview(client, day_path, owner, all_day)["preview_token"]
    assert (
        client.post(
            f"{day_path}/cancellation-preview", headers=third, json=all_day
        ).status_code
        == 404
    )
    barrier = Barrier(2, timeout=10)

    def race(action):
        with TestClient(app) as api:
            barrier.wait()
            if action == "book":
                return book(api, paths[2], third, day, day_date, 600)
            return api.post(
                f"{day_path}/cancel",
                headers=owner,
                json={
                    "target": all_day,
                    "preview_token": token,
                    "reason": "Day cancelled",
                },
            )

    with ThreadPoolExecutor(max_workers=2) as pool:
        results = list(pool.map(race, ["book", "cancel"]))
    assert sorted(result.status_code for result in results) == [200, 409]
    if results[1].status_code == 409:
        fresh = preview(client, day_path, owner, all_day)
        assert {item["status"] for item in fresh["affected"]} == {"confirmed"}
        assert cancel(all_day, fresh["preview_token"]).json() == {"cancelled_count": 1}
    assert (
        client.get(paths[0], headers=first).json()["booking"]["status"] == "cancelled"
    )
    assert client.get(paths[0], headers=first).json()["days"] == []
    assert book(client, paths[0], first, day, day_date, 600).status_code == 409
    assert (
        client.get("/api/v1/me/applications", headers=first).json()["applications"][0][
            "status"
        ]
        == "interview_required"
    )
    notices = client.get("/api/v1/me/interview-notices", headers=first).json()[
        "notices"
    ]
    assert [item["kind"] for item in notices].count("cancelled") == 1
    with draft_test_engine.connect() as connection:
        assert (
            connection.scalar(text("SELECT count(*) FROM interview_cancellations")) == 3
        )
        assert (
            connection.scalar(
                text(
                    "SELECT count(*) FROM interview_selections WHERE released_at IS NULL"
                )
            )
            == 0
        )


def test_archiving_club_preserves_cancelled_appointment_history(
    draft_client, draft_test_engine, scenario
):
    client = draft_client
    club, admin, owner = setup_club(draft_test_engine, scenario)
    student = scenario["headers"]["student"]
    application_path = eligible(client, club, admin, owner, student)
    day_date = datetime.now(timezone.utc).date() + timedelta(days=2)
    day = setup_day(client, admin, owner, day_date, [(600, 620)])
    booking = book(client, application_path, student, day, day_date, 600)
    assert booking.status_code == 200, booking.text
    day_path = f"{admin}/interview-days/{day}"
    appointment_id = client.get(f"{day_path}/schedule", headers=owner).json()["slots"][
        0
    ]["selection_id"]

    club_path = f"/api/v1/student-affairs/clubs/{club}"
    archive_preview = client.post(
        club_path + "/archive-preview", headers=scenario["headers"]["affairs"]
    )
    assert archive_preview.status_code == 200
    assert archive_preview.json()["interview_days"][0]["students"] == 1
    archived = client.post(
        club_path + "/archive",
        headers=scenario["headers"]["affairs"],
        json={
            "reason": "Building closed",
            "preview_token": archive_preview.json()["preview_token"],
        },
    )
    assert archived.status_code == 200, archived.text
    calendar = client.get("/api/v1/me/interview-appointments", headers=student).json()[
        "appointments"
    ]
    assert calendar[0]["status"] == "cancelled"
    assert calendar[0]["cancellation_reason"] == "Building closed"
    details = client.get(application_path, headers=student)
    assert details.status_code == 200, details.text
    assert details.json()["days"] == []
    history = details.json()["booking"]
    assert history["day_id"] == day and history["day"] == day_date.isoformat()
    assert history["status"] == "cancelled"
    assert datetime.fromisoformat(history["starts_at"]) == instant(day_date, 600)
    assert datetime.fromisoformat(history["ends_at"]) == instant(day_date, 620)
    assert client.get(application_path, headers=owner).status_code == 404
    assert (
        client.get(application_path, headers=scenario["headers"]["affairs"]).status_code
        == 403
    )
    assert client.get(f"{day_path}/schedule", headers=owner).status_code == 404
    assert client.delete(application_path, headers=student).status_code == 404
    attendance = client.put(
        f"{day_path}/appointments/{appointment_id}/attendance",
        headers=owner,
        json={"status": "no_show"},
    )
    assert attendance.status_code == 404

    reactivated = client.post(
        club_path + "/reactivate", headers=scenario["headers"]["affairs"], json={}
    )
    assert reactivated.status_code == 200, reactivated.text
    assert client.get(application_path, headers=student).json() == details.json()
    assert (
        book(client, application_path, student, day, day_date, 600).status_code == 409
    )
    assert (
        client.get("/api/v1/me/interview-appointments", headers=student).json()[
            "appointments"
        ]
        == calendar
    )
