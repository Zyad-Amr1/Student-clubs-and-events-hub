from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from uuid import uuid4

import pytest
from sqlalchemy import text
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.auth.passwords import hash_password
from app.models.club import Club
from app.models.club_administrator import ClubAdministrator
from app.models.club_head_request import ClubHeadRequest
from app.models.event import Event
from app.models.user import AccountType, User


def _create_user_direct(
    engine, email: str, password: str, account_type: AccountType = AccountType.STUDENT
) -> User:
    with Session(engine) as db:
        user = User(
            full_name="Security QA User",
            email=email,
            university_id=f"U{uuid4().hex[:8]}",
            password_hash=hash_password(password),
            account_type=account_type,
            is_active=True,
        )
        db.add(user)
        db.commit()
        db.refresh(user)
        return user


def _login(client, email: str, password: str) -> str:
    res = client.post("/api/v1/auth/login", json={"email": email, "password": password})
    assert res.status_code == 200, res.text
    return res.json()["access_token"]


def _create_club_direct(engine, name: str) -> Club:
    with Session(engine) as db:
        club = Club(
            name=name,
            description="QA Security Test Club",
            category="Tech",
            approval_status="approved",
            is_active=True,
        )
        db.add(club)
        db.commit()
        db.refresh(club)
        return club


class TestAuthSessionSecurityAndIsolation:
    def test_password_change_revokes_other_active_sessions(self, auth_client, migrated_engine):
        """Keep the current session, revoke this user's other sessions, and isolate accounts."""
        email = f"password_change_{uuid4().hex[:8]}@campus.edu"
        unrelated_email = f"unrelated_{uuid4().hex[:8]}@campus.edu"
        old_pw = "OldStrongPass123!"
        new_pw = "NewStrongPass456!"
        _create_user_direct(migrated_engine, email, old_pw)
        _create_user_direct(migrated_engine, unrelated_email, old_pw)

        token_current = _login(auth_client, email, old_pw)
        token_other_device = _login(auth_client, email, old_pw)
        token_unrelated = _login(auth_client, unrelated_email, old_pw)
        change_res = auth_client.post(
            "/api/v1/auth/me/password",
            json={
                "current_password": old_pw,
                "new_password": new_pw,
                "confirm_password": new_pw,
            },
            headers={"Authorization": f"Bearer {token_current}"},
        )
        assert change_res.status_code == 204, change_res.text

        current_res = auth_client.get(
            "/api/v1/auth/me",
            headers={"Authorization": f"Bearer {token_current}"},
        )
        other_device_res = auth_client.get(
            "/api/v1/auth/me",
            headers={"Authorization": f"Bearer {token_other_device}"},
        )
        unrelated_res = auth_client.get(
            "/api/v1/auth/me",
            headers={"Authorization": f"Bearer {token_unrelated}"},
        )
        assert current_res.status_code == 200
        assert other_device_res.status_code == 401
        assert unrelated_res.status_code == 200

    def test_deactivated_user_session_rejected_immediately(self, auth_client, migrated_engine):
        """Account isolation: Deactivating an account immediately blocks active JWTs."""
        email = f"inactive_{uuid4().hex[:8]}@campus.edu"
        pw = "StrongPass123!"
        user = _create_user_direct(migrated_engine, email, pw)
        token = _login(auth_client, email, pw)

        with Session(migrated_engine) as db:
            db.execute(text("UPDATE users SET is_active = false WHERE id = :uid"), {"uid": user.id})
            db.commit()

        res = auth_client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {token}"})
        assert res.status_code == 401


class TestCrossClubAuthorizationAndRevocation:
    def test_mid_session_club_admin_revocation_blocks_club_access(self, auth_client, migrated_engine):
        """
        Authorization & Revocation: When Student Affairs revokes a Club Admin grant,
        the user's active session immediately loses management access to that club
        without affecting other clubs or their base student account.
        """
        affairs_email = f"affairs_{uuid4().hex[:8]}@campus.edu"
        admin_email = f"clubadmin_{uuid4().hex[:8]}@campus.edu"
        pw = "StrongPass123!"

        _create_user_direct(migrated_engine, affairs_email, pw, AccountType.STUDENT_AFFAIRS)
        admin_user = _create_user_direct(migrated_engine, admin_email, pw, AccountType.STUDENT)

        club_a = _create_club_direct(migrated_engine, f"Club Alpha {uuid4().hex[:6]}")
        club_b = _create_club_direct(migrated_engine, f"Club Beta {uuid4().hex[:6]}")

        affairs_token = _login(auth_client, affairs_email, pw)
        affairs_headers = {"Authorization": f"Bearer {affairs_token}"}

        # Assign admin_user to Club A
        assign_res = auth_client.put(
            f"/api/v1/auth/student-affairs/clubs/{club_a.id}/administrator",
            json={"student_id": str(admin_user.id)},
            headers=affairs_headers,
        )
        assert assign_res.status_code in (200, 204), assign_res.text

        admin_token = _login(auth_client, admin_email, pw)
        admin_headers = {"Authorization": f"Bearer {admin_token}"}

        # Verify Club A is managed, Club B is isolated
        managed_before = auth_client.get("/api/v1/auth/club-admin/clubs", headers=admin_headers)
        assert managed_before.status_code == 200
        managed_ids = [c["id"] for c in managed_before.json().get("clubs", [])]
        assert str(club_a.id) in managed_ids
        assert str(club_b.id) not in managed_ids

        # Revoke Club A grant mid-session
        revoke_res = auth_client.delete(
            f"/api/v1/auth/student-affairs/clubs/{club_a.id}/administrator",
            headers=affairs_headers,
        )
        assert revoke_res.status_code == 204

        # Active session must immediately reflect loss of Club A admin rights
        managed_after = auth_client.get("/api/v1/auth/club-admin/clubs", headers=admin_headers)
        assert managed_after.status_code in (200, 403)
        if managed_after.status_code == 200:
            assert str(club_a.id) not in [c["id"] for c in managed_after.json().get("clubs", [])]


class TestDatabaseConstraintsAndMigrationIntegrity:
    def test_single_student_affairs_account_constraint(self, migrated_engine):
        """Migration 0013: DB unique partial index enforces at most one Student Affairs account."""
        _create_user_direct(
            migrated_engine,
            f"sa1_{uuid4().hex[:8]}@campus.edu",
            "StrongPass123!",
            AccountType.STUDENT_AFFAIRS,
        )

        with pytest.raises(IntegrityError):
            _create_user_direct(
                migrated_engine,
                f"sa2_{uuid4().hex[:8]}@campus.edu",
                "StrongPass123!",
                AccountType.STUDENT_AFFAIRS,
            )

    def test_club_head_trigger_blocks_assignment_while_pending_request_exists(self, migrated_engine):
        """
        Migration 0013 Trigger (campusconnect_guard_club_head): Database trigger prevents
        inserting a club_administrators row if a pending club_head_requests row exists.
        """
        applicant = _create_user_direct(
            migrated_engine, f"app_{uuid4().hex[:8]}@campus.edu", "StrongPass123!"
        )
        other_user = _create_user_direct(
            migrated_engine, f"other_{uuid4().hex[:8]}@campus.edu", "StrongPass123!"
        )
        club = _create_club_direct(
            migrated_engine, f"Trigger Club {uuid4().hex[:6]}"
        )

        with Session(migrated_engine) as db:
            req = ClubHeadRequest(
                club_id=club.id,
                student_id=applicant.id,
                status="pending",
            )
            db.add(req)
            db.commit()
            request_id = req.id

        try:
            with Session(migrated_engine) as db:
                with pytest.raises(IntegrityError):
                    db.add(ClubAdministrator(club_id=club.id, user_id=other_user.id))
                    db.commit()
                db.rollback()
        finally:
            with Session(migrated_engine) as db:
                db.delete(db.get(ClubHeadRequest, request_id))
                db.commit()


class TestConcurrencyAndTransactionSafety:
    def test_concurrent_event_reservations_enforce_strict_capacity(self, auth_client, migrated_engine):
        """
        Concurrency Edge Case: Multiple simultaneous reservation requests for the final
        available seat must serialize safely without overbooking confirmed capacity.
        """
        club = _create_club_direct(migrated_engine, f"Concurrent Club {uuid4().hex[:6]}")
        now = datetime.now(timezone.utc)
        with Session(migrated_engine) as db:
            event = Event(
                club_id=club.id,
                title="Capacity Race Event",
                description="Concurrency check",
                venue="Hall A",
                starts_at=now + timedelta(days=2),
                ends_at=now + timedelta(days=2, hours=2),
                seat_capacity=1,
                approval_status="approved",
                is_published=True,
            )
            db.add(event)
            db.commit()
            db.refresh(event)
            event_id = event.id

        tokens = []
        for i in range(4):
            email = f"racer_{i}_{uuid4().hex[:6]}@campus.edu"
            pw = "StrongPass123!"
            _create_user_direct(migrated_engine, email, pw)
            tokens.append(_login(auth_client, email, pw))

        def attempt_reserve(tok: str):
            return auth_client.post(
                f"/api/v1/events/{event_id}/reservations",
                headers={"Authorization": f"Bearer {tok}"},
            )

        with ThreadPoolExecutor(max_workers=4) as pool:
            responses = list(pool.map(attempt_reserve, tokens))

        status_codes = [r.status_code for r in responses]
        assert status_codes == [201] * len(tokens)
        confirmed = [
            r for r in responses
            if r.status_code in (200, 201) and r.json().get("status") == "confirmed"
        ]
        # Exactly one seat is confirmed and the remaining valid requests are waitlisted.
        assert len(confirmed) == 1, f"Unexpected confirmed count: {status_codes}"
        assert sorted(r.json()["status"] for r in responses) == [
            "confirmed",
            "waitlisted",
            "waitlisted",
            "waitlisted",
        ]
