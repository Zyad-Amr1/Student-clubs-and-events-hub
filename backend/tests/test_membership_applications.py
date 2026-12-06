from test_event_creation import (
    draft_client, draft_test_engine, grant_admin, scenario, synthetic_test_password_hash,
)


def test_membership_application_and_club_scope(draft_client, draft_test_engine, scenario):
    ids, headers = scenario["ids"], scenario["headers"]
    club_id = ids["club"]
    owner, student, affairs = (headers[role] for role in ("owner", "student", "affairs"))
    path = f"/api/v1/clubs/{club_id}/applications"
    review = f"/api/v1/club-admin/clubs/{club_id}/applications"
    assert draft_client.post(path).status_code == 401
    assert draft_client.post(path, headers=affairs).status_code == 403
    assert draft_client.post(f"/api/v1/clubs/{ids['inactive']}/applications", headers=student).status_code == 404
    result = draft_client.post(path, headers=student)
    assert result.status_code == 201, result.text
    assert result.json()["status"] == "pending"
    application = result.json()["id"]
    assert draft_client.post(path, headers=student).status_code == 409
    assert draft_client.get("/api/v1/me/applications", headers=owner).json()["applications"] == []
    assert draft_client.get(review, headers=owner).status_code == 404

    grant_admin(draft_test_engine, club_id, ids["owner"])
    assert draft_client.get(review, headers=owner).json()["applications"][0]["id"] == application
    assert draft_client.get(f"/api/v1/club-admin/clubs/{ids['other']}/applications",
                            headers=owner).status_code == 404
    assert draft_client.post(f"{review}/{application}/decision", headers=student,
                             json={"decision": "accepted"}).status_code == 404
    reviewed = draft_client.post(f"{review}/{application}/decision", headers=owner,
                                 json={"decision": "interview_required"})
    assert reviewed.status_code == 200, reviewed.text
    assert reviewed.json()["interview_required_at"] is not None
    assert draft_client.get("/api/v1/me/memberships", headers=student).json()["applications"] == []
    assert draft_client.get("/api/v1/me/applications", headers=student).json()["applications"][0][
        "status"
    ] == "interview_required"

    other_club = ids["other"]
    grant_admin(draft_test_engine, other_club, ids["owner"])
    second = draft_client.post(f"/api/v1/clubs/{other_club}/applications", headers=student)
    assert second.status_code == 201, second.text
    accepted = draft_client.post(
        f"/api/v1/club-admin/clubs/{other_club}/applications/{second.json()['id']}/decision",
        headers=owner, json={"decision": "accepted"},
    )
    assert accepted.status_code == 200, accepted.text
    assert [item["id"] for item in draft_client.get(
        "/api/v1/me/memberships", headers=student
    ).json()["applications"]] == [second.json()["id"]]


def test_membership_acceptance_is_visible_and_notifies_only_the_applicant(
    draft_client, draft_test_engine, scenario,
):
    ids, headers = scenario["ids"], scenario["headers"]
    club_id = ids["club"]
    grant_admin(draft_test_engine, club_id, ids["owner"])
    submitted = draft_client.post(
        f"/api/v1/clubs/{club_id}/applications", headers=headers["student"]
    )
    application_id = submitted.json()["id"]
    decision_path = (
        f"/api/v1/club-admin/clubs/{club_id}/applications/"
        f"{application_id}/decision"
    )

    accepted = draft_client.post(
        decision_path, headers=headers["owner"], json={"decision": "accepted"}
    )
    assert accepted.status_code == 200, accepted.text
    assert accepted.json()["status"] == "accepted"
    admin_row = draft_client.get(
        f"/api/v1/club-admin/clubs/{club_id}/applications",
        headers=headers["owner"],
    ).json()["applications"][0]
    assert admin_row["status"] == "accepted"
    assert draft_client.get(
        "/api/v1/me/memberships", headers=headers["student"]
    ).json()["applications"][0]["id"] == application_id

    notices = draft_client.get(
        "/api/v1/me/notifications", headers=headers["student"]
    ).json()["notifications"]
    assert len(notices) == 1
    assert notices[0]["kind"] == "membership_accepted"
    assert notices[0]["target"]["application_id"] == application_id
    assert draft_client.get(
        "/api/v1/me/notifications", headers=headers["owner"]
    ).json()["notifications"] == []

    duplicate = draft_client.post(
        decision_path, headers=headers["owner"], json={"decision": "accepted"}
    )
    assert duplicate.status_code == 409
    assert len(draft_client.get(
        "/api/v1/me/notifications", headers=headers["student"]
    ).json()["notifications"]) == 1


def test_membership_rejection_is_a_persisted_decision_and_notification(
    draft_client, draft_test_engine, scenario,
):
    ids, headers = scenario["ids"], scenario["headers"]
    club_id = ids["club"]
    grant_admin(draft_test_engine, club_id, ids["owner"])
    application = draft_client.post(
        f"/api/v1/clubs/{club_id}/applications", headers=headers["student"]
    ).json()
    decision = draft_client.post(
        f"/api/v1/club-admin/clubs/{club_id}/applications/{application['id']}/decision",
        headers=headers["owner"],
        json={"decision": "rejected"},
    )
    assert decision.status_code == 200, decision.text
    assert decision.json()["status"] == "rejected"
    assert draft_client.get(
        "/api/v1/me/applications", headers=headers["student"]
    ).json()["applications"][0]["status"] == "rejected"
    assert draft_client.get(
        "/api/v1/me/memberships", headers=headers["student"]
    ).json()["applications"] == []
    duplicate = draft_client.post(
        f"/api/v1/clubs/{club_id}/applications", headers=headers["student"]
    )
    assert duplicate.status_code == 409
    assert duplicate.json()["detail"] == (
        "Your previous application was declined. You cannot apply again."
    )
    notices = draft_client.get(
        "/api/v1/me/notifications", headers=headers["student"]
    ).json()["notifications"]
    assert len(notices) == 1 and notices[0]["kind"] == "membership_rejected"
