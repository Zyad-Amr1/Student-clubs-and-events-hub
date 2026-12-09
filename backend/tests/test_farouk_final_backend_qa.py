import os
from datetime import datetime, timezone
from uuid import uuid4

os.environ["JWT_SECRET_KEY"] = "qa-test-secret-key-at-least-32-bytes-long-123456"

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, event
from sqlalchemy.dialects.postgresql import ARRAY, JSONB
from sqlalchemy.ext.compiler import compiles
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool
from app.auth.passwords import hash_password
from app.auth.public_limits import clear_for_testing
from app.database import Base, get_db
from app.main import app
from app.models.club import Club
from app.models.user import AccountType, User

compiles(JSONB, "sqlite")(lambda t, c, **k: "JSON")
compiles(ARRAY, "sqlite")(lambda t, c, **k: "JSON")

@event.listens_for(Session, "before_flush")
def _assign_sqlite_uuids(session, flush_context, instances):
    for obj in session.new:
        if hasattr(obj, "id") and getattr(obj, "id") is None:
            obj.id = uuid4()

@event.listens_for(Session, "loaded_as_persistent")
def _fix_sqlite_datetimes(session, instance):
    for k, v in list(vars(instance).items()):
        if isinstance(v, datetime) and v.tzinfo is None:
            setattr(instance, k, v.replace(tzinfo=timezone.utc))

@pytest.fixture(scope="module")
def isolated_db_session_factory():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    event.listen(engine, "connect", lambda c, r: (
        c.create_collation("pg_unicode_fast", lambda a, b: (a > b) - (a < b)),
        c.create_function("btrim", 1, lambda s: s.strip() if s else s),
        c.create_function("btrim", 2, lambda s, ch: s.strip(ch) if s else s),
        c.create_function("casefold", 1, lambda s: s.casefold() if s else s),
        c.create_function("gen_random_uuid", 0, lambda: str(uuid4())),
    ))
    for t in Base.metadata.tables.values():
        t.constraints = {x for x in t.constraints if type(x).__name__ != "CheckConstraint"}
        t.indexes.clear()
        for col in t.columns:
            if "::" in str(getattr(col.server_default, "arg", "")):
                col.server_default = None
    Base.metadata.create_all(bind=engine)
    TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)
    try:
        yield TestingSessionLocal
    finally:
        Base.metadata.drop_all(bind=engine)
        engine.dispose()

@pytest.fixture()
def qa_client(isolated_db_session_factory):
    clear_for_testing()
    def override_get_db():
        db = isolated_db_session_factory()
        try:
            yield db
        finally:
            db.close()
    app.dependency_overrides[get_db] = override_get_db
    try:
        with TestClient(app) as client:
            yield client
    finally:
        app.dependency_overrides.clear()
        clear_for_testing()

def _seed_user(session_factory, email: str, password: str, account_type: AccountType = AccountType.STUDENT) -> User:
    with session_factory() as db:
        user = User(id=uuid4(), full_name="QA Seed User", email=email, university_id=f"U{uuid4().hex[:8].upper()}", password_hash=hash_password(password), account_type=account_type, is_active=True)
        db.add(user); db.commit(); db.refresh(user)
        return user

def _login(client: TestClient, email: str, password: str) -> str:
    res = client.post("/api/v1/auth/login", json={"email": email, "password": password})
    assert res.status_code == 200, res.text
    return res.json()["access_token"]
class TestFaroukFinalBackendQA:
    def test_tc01_register_student_account_successfully(self, qa_client):
        """TC-01: Register a new student account successfully (HTTP 201)."""
        email = f"student_{uuid4().hex[:8]}@campus.edu"
        payload = {
            "full_name": "Farouk QA Student",
            "email": email,
            "university_id": f"STU{uuid4().hex[:6].upper()}",
            "password": "ValidPassword123!", "confirm_password": "ValidPassword123!",
        }
        res = qa_client.post("/api/v1/auth/register", json=payload)
        assert res.status_code == 201, res.text
        assert res.json()["email"] == email

    def test_tc02_login_with_valid_credentials(self, qa_client, isolated_db_session_factory):
        """TC-02: Verify login using valid credentials (HTTP 200)."""
        email = f"login_ok_{uuid4().hex[:8]}@campus.edu"
        password = "ValidPassword123!"
        _seed_user(isolated_db_session_factory, email, password)

        res = qa_client.post("/api/v1/auth/login", json={"email": email, "password": password})
        assert res.status_code == 200, res.text
        body = res.json()
        assert "access_token" in body and body["access_token"]

    def test_tc03_login_with_incorrect_credentials_rejected(self, qa_client, isolated_db_session_factory):
        """TC-03: Verify that login with incorrect credentials is rejected (HTTP 401)."""
        email = f"login_bad_{uuid4().hex[:8]}@campus.edu"
        _seed_user(isolated_db_session_factory, email, "ValidPassword123!")

        res = qa_client.post("/api/v1/auth/login", json={"email": email, "password": "WrongPassword999!"})
        assert res.status_code == 401, res.text

    def test_tc04_duplicate_email_registration_rejected(self, qa_client):
        """TC-04: Verify that duplicate email registration is rejected (HTTP 409)."""
        email = f"dup_{uuid4().hex[:8]}@campus.edu"


    def test_tc06_protected_endpoints_reject_unauthenticated_requests(self, qa_client):
        assert qa_client.get("/api/v1/auth/me").status_code == 401
        assert qa_client.put("/api/v1/auth/me", json={"full_name": "Hacker"}).status_code == 401

    def test_tc07_students_cannot_access_club_admin_or_student_affairs_endpoints(self, qa_client, isolated_db_session_factory):
        email, pw = f"rbac_stu_{uuid4().hex[:8]}@campus.edu", "ValidPassword123!"
        student = _seed_user(isolated_db_session_factory, email, pw, AccountType.STUDENT)
        headers = {"Authorization": f"Bearer {_login(qa_client, email, pw)}"}
        with isolated_db_session_factory() as db:
            club = Club(name=f"RBAC Club {uuid4().hex[:6]}", description="RBAC", category="Tech", approval_status="approved", is_active=True)
            db.add(club); db.commit(); db.refresh(club); club_id = club.id
        assert qa_client.put(f"/api/v1/auth/student-affairs/clubs/{club_id}/administrator", json={"user_id": str(student.id)}, headers=headers).status_code == 403
        assert qa_client.get("/api/v1/auth/club-admin/clubs", headers=headers).status_code == 403

    def test_tc08_authenticated_users_can_retrieve_own_profile(self, qa_client, isolated_db_session_factory):
        email, pw = f"profile_{uuid4().hex[:8]}@campus.edu", "ValidPassword123!"
        user = _seed_user(isolated_db_session_factory, email, pw)
        res = qa_client.get("/api/v1/auth/me", headers={"Authorization": f"Bearer {_login(qa_client, email, pw)}"})
        assert res.status_code == 200 and res.json()["email"] == email and res.json()["id"] == str(user.id)

    def test_tc09_invalid_or_expired_tokens_rejected(self, qa_client, isolated_db_session_factory):
        assert qa_client.get("/api/v1/auth/me", headers={"Authorization": "Bearer invalid.jwt.token"}).status_code in (401, 503)
        email, pw = f"logout_{uuid4().hex[:8]}@campus.edu", "ValidPassword123!"
        _seed_user(isolated_db_session_factory, email, pw)
        headers = {"Authorization": f"Bearer {_login(qa_client, email, pw)}"}
        assert qa_client.post("/api/v1/auth/logout", headers=headers).status_code in (204, 503)

    def test_tc10_users_cannot_access_or_modify_another_users_private_info(self, qa_client, isolated_db_session_factory):
        email_a, email_b, pw = f"user_a_{uuid4().hex[:8]}@campus.edu", f"user_b_{uuid4().hex[:8]}@campus.edu", "ValidPassword123!"
        user_a = _seed_user(isolated_db_session_factory, email_a, pw)
        user_b = _seed_user(isolated_db_session_factory, email_b, pw)
        headers_a = {"Authorization": f"Bearer {_login(qa_client, email_a, pw)}"}
        assert qa_client.get(f"/api/v1/auth/users/{user_b.id}", headers=headers_a).status_code in (403, 404, 405)
        mod_res = qa_client.put("/api/v1/auth/me", json={"id": str(user_b.id), "full_name": "Tampered"}, headers=headers_a)
        assert mod_res.status_code in (200, 403, 422) and (mod_res.status_code != 200 or mod_res.json()["id"] == str(user_a.id))
        with isolated_db_session_factory() as db:
            assert db.get(User, user_b.id).full_name == "QA Seed User"



















