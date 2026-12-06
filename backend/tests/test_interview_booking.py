from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from threading import Barrier

from fastapi.testclient import TestClient

from app.clubs import interview_router
from app.main import app
from test_event_creation import (
    draft_client, draft_test_engine, grant_admin, scenario, synthetic_test_password_hash,
)
from test_event_reservations import add_student


def test_interview_booking_capacity_fcfs_and_partial_publication(
    draft_client, draft_test_engine, scenario, synthetic_test_password_hash,
):
    club = scenario["ids"]["club"]
    owner = scenario["headers"]["owner"]
    first = scenario["headers"]["student"]
    _, second = add_student(draft_client, draft_test_engine, synthetic_test_password_hash, "interview-second")
    _, third = add_student(draft_client, draft_test_engine, synthetic_test_password_hash, "interview-third")
    grant_admin(draft_test_engine, club, scenario["ids"]["owner"])
    admin = f"/api/v1/club-admin/clubs/{club}"
    days = f"{admin}/interview-days"
    date = datetime.now(timezone.utc).date() + timedelta(days=2)
    day_url = f"{days}/by-date/{date}"
    setup = {"capacity": 1, "duration_minutes": 20, "periods": [
        {"start_minute": 540, "end_minute": 560},
        {"start_minute": 600, "end_minute": 620},
    ]}
    assert draft_client.put(day_url, headers=first, json=setup).status_code == 404
    assert draft_client.put(day_url, headers=owner, json={**setup, "periods": [
        {"start_minute": 540, "end_minute": 580},
        {"start_minute": 550, "end_minute": 590},
    ]}).status_code == 422
    day = draft_client.put(day_url, headers=owner, json=setup)
    assert day.status_code == 200, day.text
    day_id = day.json()["id"]
    assert draft_client.get(days, headers=owner).json()["days"][0]["id"] == day_id
    schedule_path = f"{days}/{day_id}/schedule"

    paths = []
    for credentials in (first, second, third):
        created = draft_client.post(f"/api/v1/clubs/{club}/applications", headers=credentials)
        assert created.status_code == 201, created.text
        application = created.json()["id"]
        path = f"/api/v1/me/applications/{application}/interview"
        assert draft_client.put(path, headers=credentials, json={"day_id": day_id}).status_code == 409
        assert draft_client.post(f"{admin}/applications/{application}/decision", headers=owner,
                                 json={"decision": "interview_required"}).status_code == 200
        paths.append(path)

    barrier = Barrier(2, timeout=10)

    def select_day(index, headers):
        with TestClient(app) as client:
            barrier.wait()
            return client.put(paths[index], headers=headers, json={"day_id": day_id})

    with ThreadPoolExecutor(max_workers=2) as pool:
        actions = [pool.submit(select_day, index, headers)
                   for index, headers in enumerate((first, second))]
        responses = [action.result(timeout=20) for action in actions]
    assert sorted(item.status_code for item in responses) == [200, 409]
    winner = next(i for i, response in enumerate(responses) if response.status_code == 200)
    assert responses[winner].json()["starts_at"] is None
    assert draft_client.delete(paths[winner], headers=(first, second)[winner]).status_code == 204
    alternate = draft_client.put(f"{days}/by-date/{date + timedelta(days=1)}",
                                  headers=owner, json=setup).json()
    assert draft_client.put(paths[0], headers=first, json={"day_id": alternate["id"]}).status_code == 200
    assert draft_client.put(paths[0], headers=first, json={"day_id": day_id}).status_code == 200
    assert draft_client.put(paths[1], headers=second, json={"day_id": alternate["id"]}).status_code == 200

    assert draft_client.put(day_url, headers=owner, json={**setup, "capacity": 3}).status_code == 200
    for index, credentials in ((2, third), (1, second), (0, first)):
        response = draft_client.put(paths[index], headers=credentials, json={"day_id": day_id})
        assert response.status_code == 200, response.text
        assert response.json()["status"] == "unscheduled"
    assert draft_client.get(paths[0], headers=second).status_code == 404
    assert draft_client.put(day_url, headers=owner, json=setup).status_code == 409
    preview = draft_client.get(schedule_path, headers=owner).json()["slots"]
    assert [row["status"] for row in preview] == ["proposed", "proposed", "unscheduled"]
    assert preview[0]["applicant_name"] == "Synthetic Regular Student"
    assert preview[1]["applicant_name"] == "Additional Student interview-second"
    assert datetime.fromisoformat(preview[0]["starts_at"]).astimezone(timezone.utc).hour == 9
    assert datetime.fromisoformat(preview[1]["starts_at"]).astimezone(timezone.utc).hour == 10

    def publish(slot):
        return {"appointments": [{key: slot[key] for key in ("selection_id", "starts_at", "ends_at")}]}

    awaiting = draft_client.get(
        "/api/v1/me/interview-appointments", headers=first
    ).json()["appointments"]
    assert len(awaiting) == 1
    assert awaiting[0]["status"] == "unscheduled"
    assert awaiting[0]["starts_at"] is None
    assert awaiting[0]["day"] == date.isoformat()
    application_summary = draft_client.get(
        "/api/v1/me/applications", headers=first, params={"club_id": club}
    ).json()["applications"][0]
    assert application_summary["interview_booking"]["status"] == "unscheduled"
    assert application_summary["interview_booking"]["starts_at"] is None
    assert draft_client.post(schedule_path, headers=owner, json=publish(preview[0])).status_code == 204
    published_notices = draft_client.get(
        "/api/v1/me/notifications", headers=first
    ).json()["notifications"]
    assert any(
        notice["kind"] == "interview_appointment_published"
        for notice in published_notices
    )
    appointments = draft_client.get("/api/v1/me/interview-appointments", headers=first).json()["appointments"]
    assert len(appointments) == 1 and appointments[0]["notice"]
    second_calendar = draft_client.get(
        "/api/v1/me/interview-appointments", headers=second
    ).json()["appointments"]
    assert len(second_calendar) == 1 and second_calendar[0]["status"] == "unscheduled"
    assert draft_client.delete(paths[0], headers=first).status_code == 409
    box = draft_client.get(paths[0], headers=first).json()["booking"]
    assert box["status"] == "confirmed"
    assert draft_client.put(day_url, headers=owner, json={**setup, "capacity": 3, "periods": []}).status_code == 409

    rerun = draft_client.get(schedule_path, headers=owner).json()["slots"]
    assert rerun[0]["status"] == "confirmed"
    assert datetime.fromisoformat(rerun[0]["starts_at"]) == datetime.fromisoformat(preview[0]["starts_at"])
    assert rerun[1]["status"] == "proposed"
    assert rerun[2]["status"] == "unscheduled"
    assert draft_client.post(schedule_path, headers=owner, json=publish(rerun[1])).status_code == 204

    other = scenario["ids"]["other"]
    grant_admin(draft_test_engine, other, scenario["ids"]["owner"])
    other_admin = f"/api/v1/club-admin/clubs/{other}"
    other_days = f"{other_admin}/interview-days"
    other_day = draft_client.put(f"{other_days}/by-date/{date}", headers=owner,
                                 json={**setup, "periods": setup["periods"][:1]}).json()["id"]
    other_application = draft_client.post(f"/api/v1/clubs/{other}/applications",
                                          headers=first).json()["id"]
    assert draft_client.post(f"{other_admin}/applications/{other_application}/decision",
                             headers=owner, json={"decision": "interview_required"}).status_code == 200
    assert draft_client.put(f"/api/v1/me/applications/{other_application}/interview",
                            headers=first, json={"day_id": other_day}).status_code == 200
    other_schedule = draft_client.get(f"{other_days}/{other_day}/schedule", headers=owner).json()
    assert other_schedule["slots"][0]["status"] == "unscheduled"


def test_later_applicant_can_be_scheduled_after_published_appointment_with_break(
    draft_client, draft_test_engine, scenario, synthetic_test_password_hash,
):
    """Reproduce the reported incremental schedule on a fresh future day."""
    club = scenario["ids"]["club"]
    owner = scenario["headers"]["owner"]
    first = scenario["headers"]["student"]
    _, second = add_student(
        draft_client, draft_test_engine, synthetic_test_password_hash, "later-interview-applicant"
    )
    grant_admin(draft_test_engine, club, scenario["ids"]["owner"])
    admin = f"/api/v1/club-admin/clubs/{club}"
    days = f"{admin}/interview-days"
    date = datetime.now(timezone.utc).date() + timedelta(days=3)
    created_day = draft_client.put(
        f"{days}/by-date/{date}",
        headers=owner,
        json={"capacity": 2, "duration_minutes": 10, "periods": [
            {"start_minute": 540, "end_minute": 550},
        ]},
    )
    assert created_day.status_code == 200, created_day.text
    assert created_day.json()["break_minutes"] == 5
    day_id = created_day.json()["id"]
    schedule = f"{days}/{day_id}/schedule"

    def require_interview(headers):
        response = draft_client.post(f"/api/v1/clubs/{club}/applications", headers=headers)
        assert response.status_code == 201, response.text
        application_id = response.json()["id"]
        decision = draft_client.post(
            f"{admin}/applications/{application_id}/decision",
            headers=owner,
            json={"decision": "interview_required"},
        )
        assert decision.status_code == 200, decision.text
        selection = draft_client.put(
            f"/api/v1/me/applications/{application_id}/interview",
            headers=headers,
            json={"day_id": day_id},
        )
        assert selection.status_code == 200, selection.text
        return application_id

    first_application = require_interview(first)
    initial = draft_client.get(schedule, headers=owner).json()["slots"]
    assert len(initial) == 1 and initial[0]["status"] == "proposed"
    first_appointment = {
        key: initial[0][key] for key in ("selection_id", "starts_at", "ends_at")
    }
    assert draft_client.post(
        schedule, headers=owner, json={"appointments": [first_appointment]}
    ).status_code == 204

    second_application = require_interview(second)
    assert first_application != second_application
    incremental = draft_client.get(schedule, headers=owner).json()["slots"]
    confirmed = next(row for row in incremental if row["status"] == "confirmed")
    unscheduled = next(row for row in incremental if row["status"] == "unscheduled")
    assert datetime.fromisoformat(confirmed["starts_at"]) == datetime.fromisoformat(
        first_appointment["starts_at"]
    )
    assert datetime.fromisoformat(confirmed["ends_at"]) == datetime.fromisoformat(
        first_appointment["ends_at"]
    )
    assert "required break" in unscheduled["unscheduled_reason"]

    extended = draft_client.put(
        f"{days}/by-date/{date}",
        headers=owner,
        json={"capacity": 2, "duration_minutes": 10, "periods": [
            {"start_minute": 540, "end_minute": 565},
        ]},
    )
    assert extended.status_code == 200, extended.text
    assert datetime.fromisoformat(confirmed["starts_at"]) == datetime.fromisoformat(
        first_appointment["starts_at"]
    )
    incremental = draft_client.get(schedule, headers=owner).json()["slots"]
    confirmed = next(row for row in incremental if row["status"] == "confirmed")
    proposed = next(row for row in incremental if row["status"] == "proposed")
    first_end = datetime.fromisoformat(first_appointment["ends_at"])
    second_start = datetime.fromisoformat(proposed["starts_at"])
    assert second_start - first_end == timedelta(minutes=5)
    assert draft_client.post(
        schedule,
        headers=owner,
        json={"appointments": [{key: proposed[key] for key in ("selection_id", "starts_at", "ends_at")}]},
    ).status_code == 204
    final = draft_client.get(schedule, headers=owner).json()["slots"]
    final_first = next(row for row in final if row["selection_id"] == first_appointment["selection_id"])
    assert datetime.fromisoformat(final_first["starts_at"]) == datetime.fromisoformat(
        first_appointment["starts_at"]
    )
    assert len(draft_client.get("/api/v1/me/interview-appointments", headers=second).json()["appointments"]) == 1
    confirmed_application = draft_client.get(
        "/api/v1/me/applications", headers=second, params={"club_id": club}
    ).json()["applications"][0]
    assert confirmed_application["interview_booking"]["status"] == "confirmed"
    assert datetime.fromisoformat(confirmed_application["interview_booking"]["starts_at"]) == second_start


def test_incremental_schedule_starts_after_existing_confirmed_fcfs_appointment(
    draft_client, draft_test_engine, scenario, synthetic_test_password_hash,
):
    """A later FCFS applicant must not be placed before an existing confirmed slot."""
    club = scenario["ids"]["club"]
    owner = scenario["headers"]["owner"]
    first = scenario["headers"]["student"]
    _, second = add_student(
        draft_client, draft_test_engine, synthetic_test_password_hash, "incremental-later-applicant"
    )
    grant_admin(draft_test_engine, club, scenario["ids"]["owner"])
    admin = f"/api/v1/club-admin/clubs/{club}"
    days = f"{admin}/interview-days"
    day_date = datetime.now(timezone.utc).date() + timedelta(days=4)
    day_url = f"{days}/by-date/{day_date}"
    created = draft_client.put(
        day_url,
        headers=owner,
        json={"capacity": 2, "duration_minutes": 10, "periods": [
            {"start_minute": 660, "end_minute": 670},
        ]},
    )
    assert created.status_code == 200, created.text
    day_id = created.json()["id"]

    def apply_for_interview(headers):
        response = draft_client.post(f"/api/v1/clubs/{club}/applications", headers=headers)
        assert response.status_code == 201, response.text
        application_id = response.json()["id"]
        decision = draft_client.post(
            f"{admin}/applications/{application_id}/decision",
            headers=owner,
            json={"decision": "interview_required"},
        )
        assert decision.status_code == 200, decision.text
        selection = draft_client.put(
            f"/api/v1/me/applications/{application_id}/interview",
            headers=headers,
            json={"day_id": day_id},
        )
        assert selection.status_code == 200, selection.text
        return application_id

    first_application = apply_for_interview(first)
    schedule = f"{days}/{day_id}/schedule"
    first_preview = draft_client.get(schedule, headers=owner).json()["slots"]
    assert len(first_preview) == 1 and first_preview[0]["status"] == "proposed"
    first_slot = first_preview[0]
    assert datetime.fromisoformat(first_slot["starts_at"]).hour == 11
    published = draft_client.post(
        schedule,
        headers=owner,
        json={"appointments": [{key: first_slot[key] for key in (
            "selection_id", "starts_at", "ends_at",
        )}]},
    )
    assert published.status_code == 204

    # Extending earlier availability must not let a later FCFS applicant jump ahead.
    extended = draft_client.put(
        day_url,
        headers=owner,
        json={"capacity": 2, "duration_minutes": 10, "periods": [
            {"start_minute": 540, "end_minute": 720},
        ]},
    )
    assert extended.status_code == 200, extended.text
    second_application = apply_for_interview(second)
    assert second_application != first_application

    incremental = draft_client.get(schedule, headers=owner).json()["slots"]
    first_confirmed = next(row for row in incremental if row["selection_id"] == first_slot["selection_id"])
    second_proposed = next(row for row in incremental if row["status"] == "proposed")
    assert datetime.fromisoformat(first_confirmed["starts_at"]) == datetime.fromisoformat(
        first_slot["starts_at"]
    )
    assert datetime.fromisoformat(first_confirmed["ends_at"]) == datetime.fromisoformat(
        first_slot["ends_at"]
    )
    assert datetime.fromisoformat(second_proposed["starts_at"]) - datetime.fromisoformat(
        first_slot["ends_at"]
    ) == timedelta(minutes=5)


def test_student_cannot_select_a_day_after_its_availability_window_has_ended(
    draft_client, draft_test_engine, scenario, monkeypatch,
):
    now = datetime(2033, 7, 2, 17, 0, tzinfo=timezone.utc)
    monkeypatch.setattr(interview_router, "utcnow", lambda: now)
    club = scenario["ids"]["club"]
    owner = scenario["headers"]["owner"]
    student = scenario["headers"]["student"]
    grant_admin(draft_test_engine, club, scenario["ids"]["owner"])
    admin = f"/api/v1/club-admin/clubs/{club}"
    day_response = draft_client.put(
        f"{admin}/interview-days/by-date/{now.date()}",
        headers=owner,
        json={"capacity": 2, "duration_minutes": 10, "periods": [
            {"start_minute": 420, "end_minute": 600},
        ]},
    )
    assert day_response.status_code == 200, day_response.text
    day_id = day_response.json()["id"]
    application = draft_client.post(
        f"/api/v1/clubs/{club}/applications", headers=student
    ).json()
    assert draft_client.post(
        f"{admin}/applications/{application['id']}/decision",
        headers=owner,
        json={"decision": "interview_required"},
    ).status_code == 200

    state = draft_client.get(
        f"/api/v1/me/applications/{application['id']}/interview", headers=student
    ).json()
    assert state["days"][0]["can_select"] is False
    assert "availability has ended" in state["days"][0]["availability_message"]
    rejected = draft_client.put(
        f"/api/v1/me/applications/{application['id']}/interview",
        headers=student,
        json={"day_id": day_id},
    )
    assert rejected.status_code == 409
    assert "availability has ended" in rejected.json()["detail"]
