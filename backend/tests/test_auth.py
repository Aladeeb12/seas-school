from collections.abc import Generator
from datetime import UTC, datetime, timedelta
from uuid import UUID, uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config import Settings, get_settings
from app.core.database import get_db
from app.main import create_app
from app.core.security import hash_password
from app.models import (
    AuthLoginAttempt,
    Base,
    BootstrapState,
    InstitutionMembership,
    User,
    UserInvitation,
)


BOOTSTRAP_TOKEN = "test-bootstrap-token-with-at-least-32-characters"
ADMIN_EMAIL = "admin@example.test"
ADMIN_PASSWORD = "correct-horse-battery-staple"


@pytest.fixture
def test_client() -> Generator[tuple[TestClient, sessionmaker[Session]], None, None]:
    engine = create_engine(
        "sqlite+pysqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    Base.metadata.create_all(engine)
    session_factory = sessionmaker(bind=engine, expire_on_commit=False)
    with session_factory() as db:
        db.add(BootstrapState(id=1, completed=False))
        db.commit()
    settings = Settings(
        environment="test",
        database_url="sqlite+pysqlite://",
        jwt_secret="test-signing-secret-with-more-than-48-characters",
        jwt_issuer="seas-test",
        bootstrap_token=BOOTSTRAP_TOKEN,
        access_token_minutes=15,
        refresh_token_days=7,
    )
    app = create_app()

    def override_get_db() -> Generator[Session, None, None]:
        with session_factory() as db:
            yield db

    app.dependency_overrides[get_db] = override_get_db
    app.dependency_overrides[get_settings] = lambda: settings
    with TestClient(app) as client:
        yield client, session_factory
    app.dependency_overrides.clear()
    engine.dispose()


def _bootstrap(client: TestClient, token: str = BOOTSTRAP_TOKEN):
    return client.post(
        "/api/v1/auth/bootstrap",
        headers={"X-Bootstrap-Token": token},
        json={
            "institution_name": "مدرسة الاختبار",
            "institution_slug": "test-school",
            "admin_email": ADMIN_EMAIL,
            "admin_full_name": "مدير الاختبار",
            "password": ADMIN_PASSWORD,
        },
    )


def test_bootstrap_is_secret_gated_and_one_time(test_client) -> None:
    client, _ = test_client
    assert _bootstrap(client, "wrong-token").status_code == 401
    response = _bootstrap(client)
    assert response.status_code == 201
    assert response.json()["token_type"] == "bearer"
    assert _bootstrap(client).status_code == 409


def test_login_me_and_institution_tenant_scope(test_client) -> None:
    client, _ = test_client
    assert _bootstrap(client).status_code == 201
    login_response = client.post(
        "/api/v1/auth/login",
        json={"email": ADMIN_EMAIL.upper(), "password": ADMIN_PASSWORD},
    )
    assert login_response.status_code == 200
    tokens = login_response.json()
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}

    me = client.get("/api/v1/auth/me", headers=headers)
    assert me.status_code == 200
    assert me.json()["email"] == ADMIN_EMAIL
    memberships = me.json()["memberships"]
    assert len(memberships) == 1
    institution_id = memberships[0]["institution_id"]
    context = client.get(f"/api/v1/institutions/{institution_id}/context", headers=headers)
    assert context.status_code == 200
    assert context.json()["role"] == "institution_admin"

    unrelated = client.get(
        f"/api/v1/institutions/{uuid4()}/context",
        headers=headers,
    )
    assert unrelated.status_code == 404


def test_refresh_rotation_and_logout_revoke_the_access_session(test_client) -> None:
    client, _ = test_client
    initial = _bootstrap(client).json()
    rotated_response = client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": initial["refresh_token"]},
    )
    assert rotated_response.status_code == 200
    rotated = rotated_response.json()

    replay = client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": initial["refresh_token"]},
    )
    assert replay.status_code == 401

    headers = {"Authorization": f"Bearer {rotated['access_token']}"}
    logout_response = client.post("/api/v1/auth/logout", headers=headers)
    assert logout_response.status_code == 200
    assert client.get("/api/v1/auth/me", headers=headers).status_code == 401
    assert (
        client.post(
            "/api/v1/auth/refresh",
            json={"refresh_token": rotated["refresh_token"]},
        ).status_code
        == 401
    )


def test_disabled_membership_loses_tenant_access_immediately(test_client) -> None:
    client, session_factory = test_client
    tokens = _bootstrap(client).json()
    headers = {"Authorization": f"Bearer {tokens['access_token']}"}
    me = client.get("/api/v1/auth/me", headers=headers).json()
    institution_id = me["memberships"][0]["institution_id"]

    with session_factory() as db:
        membership = db.scalar(
            select(InstitutionMembership).where(
                InstitutionMembership.institution_id == UUID(institution_id)
            )
        )
        assert membership is not None
        membership.status = "inactive"
        db.commit()

    response = client.get(f"/api/v1/institutions/{institution_id}/context", headers=headers)
    assert response.status_code == 404


def _institution_id(client: TestClient, access_token: str) -> str:
    headers = {"Authorization": f"Bearer {access_token}"}
    me = client.get("/api/v1/auth/me", headers=headers)
    assert me.status_code == 200
    return me.json()["memberships"][0]["institution_id"]


def test_invitation_is_single_use_and_never_stores_the_raw_token(test_client) -> None:
    client, session_factory = test_client
    admin_tokens = _bootstrap(client).json()
    headers = {"Authorization": f"Bearer {admin_tokens['access_token']}"}
    institution_id = _institution_id(client, admin_tokens["access_token"])

    invitation_response = client.post(
        f"/api/v1/institutions/{institution_id}/invitations",
        headers=headers,
        json={"email": "teacher@example.test", "role": "teacher"},
    )
    assert invitation_response.status_code == 201
    invitation = invitation_response.json()
    assert invitation["role"] == "teacher"
    assert invitation["token"]

    with session_factory() as db:
        stored = db.get(UserInvitation, UUID(invitation["invitation_id"]))
        assert stored is not None
        assert stored.token_hash != invitation["token"]
        assert len(stored.token_hash) == 64

    duplicate = client.post(
        f"/api/v1/institutions/{institution_id}/invitations",
        headers=headers,
        json={"email": "teacher@example.test", "role": "teacher"},
    )
    assert duplicate.status_code == 409

    accepted = client.post(
        "/api/v1/auth/invitations/accept",
        json={
            "invitation_token": invitation["token"],
            "email": "TEACHER@example.test",
            "full_name": "معلم تجريبي",
            "password": "teacher-long-password",
        },
    )
    assert accepted.status_code == 201
    assert accepted.json()["token_type"] == "bearer"

    replay = client.post(
        "/api/v1/auth/invitations/accept",
        json={
            "invitation_token": invitation["token"],
            "email": "teacher@example.test",
            "full_name": "معلم تجريبي",
            "password": "teacher-long-password",
        },
    )
    assert replay.status_code == 400

    teacher_headers = {"Authorization": f"Bearer {accepted.json()['access_token']}"}
    teacher_me = client.get("/api/v1/auth/me", headers=teacher_headers)
    assert teacher_me.status_code == 200
    assert teacher_me.json()["memberships"] == [
        {"institution_id": institution_id, "role": "teacher"}
    ]

    teacher_audit = client.get(
        f"/api/v1/institutions/{institution_id}/audit-events",
        headers=teacher_headers,
    )
    assert teacher_audit.status_code == 403

    admin_audit = client.get(
        f"/api/v1/institutions/{institution_id}/audit-events",
        headers=headers,
    )
    assert admin_audit.status_code == 200
    assert "invitation.accepted" in {
        event["action"] for event in admin_audit.json()
    }
    assert invitation["token"] not in admin_audit.text


def test_invitation_is_bound_to_email_and_expiry(test_client) -> None:
    client, session_factory = test_client
    admin_tokens = _bootstrap(client).json()
    headers = {"Authorization": f"Bearer {admin_tokens['access_token']}"}
    institution_id = _institution_id(client, admin_tokens["access_token"])
    created = client.post(
        f"/api/v1/institutions/{institution_id}/invitations",
        headers=headers,
        json={"email": "registrar@example.test", "role": "registrar"},
    )
    assert created.status_code == 201
    invitation = created.json()

    wrong_email = client.post(
        "/api/v1/auth/invitations/accept",
        json={
            "invitation_token": invitation["token"],
            "email": "other@example.test",
            "full_name": "Registrar User",
            "password": "registrar-long-password",
        },
    )
    assert wrong_email.status_code == 400

    with session_factory() as db:
        stored = db.get(UserInvitation, UUID(invitation["invitation_id"]))
        assert stored is not None
        stored.expires_at = datetime.now(UTC) - timedelta(minutes=1)
        db.commit()

    expired = client.post(
        "/api/v1/auth/invitations/accept",
        json={
            "invitation_token": invitation["token"],
            "email": "registrar@example.test",
            "full_name": "Registrar User",
            "password": "registrar-long-password",
        },
    )
    assert expired.status_code == 400


def test_member_management_keeps_one_active_institution_admin(test_client) -> None:
    client, session_factory = test_client
    admin_tokens = _bootstrap(client).json()
    headers = {"Authorization": f"Bearer {admin_tokens['access_token']}"}
    institution_id = _institution_id(client, admin_tokens["access_token"])

    with session_factory() as db:
        second_user = User(
            email="second-admin@example.test",
            full_name="Second Admin",
            password_hash=hash_password("second-admin-long-password"),
        )
        db.add(second_user)
        db.commit()

    added = client.post(
        f"/api/v1/institutions/{institution_id}/members",
        headers=headers,
        json={"email": "second-admin@example.test", "role": "school_admin"},
    )
    assert added.status_code == 201
    second_membership_id = added.json()["membership_id"]

    promoted = client.patch(
        f"/api/v1/institutions/{institution_id}/members/{second_membership_id}",
        headers=headers,
        json={"role": "institution_admin"},
    )
    assert promoted.status_code == 200

    original_me = client.get("/api/v1/auth/me", headers=headers).json()
    with session_factory() as db:
        original = db.scalar(
            select(InstitutionMembership).where(
                InstitutionMembership.institution_id == UUID(institution_id),
                InstitutionMembership.user_id == UUID(original_me["id"]),
            )
        )
        assert original is not None
        original_membership_id = original.id

    demoted = client.patch(
        f"/api/v1/institutions/{institution_id}/members/{original_membership_id}",
        headers=headers,
        json={"role": "school_admin"},
    )
    assert demoted.status_code == 200

    second_admin_login = client.post(
        "/api/v1/auth/login",
        json={
            "email": "second-admin@example.test",
            "password": "second-admin-long-password",
        },
    )
    assert second_admin_login.status_code == 200
    second_admin_headers = {"Authorization": f"Bearer {second_admin_login.json()['access_token']}"}

    final_admin_removal = client.patch(
        f"/api/v1/institutions/{institution_id}/members/{second_membership_id}",
        headers=second_admin_headers,
        json={"status": "inactive"},
    )
    assert final_admin_removal.status_code == 409

    members = client.get(
        f"/api/v1/institutions/{institution_id}/members",
        headers=second_admin_headers,
    )
    assert members.status_code == 200
    assert len(members.json()) == 2

    audit = client.get(
        f"/api/v1/institutions/{institution_id}/audit-events",
        headers=second_admin_headers,
    )
    assert audit.status_code == 200
    actions = {event["action"] for event in audit.json()}
    assert "member.added" in actions
    assert "member.updated" in actions


def test_pending_invitation_can_be_listed_and_revoked(test_client) -> None:
    client, _ = test_client
    admin_tokens = _bootstrap(client).json()
    headers = {"Authorization": f"Bearer {admin_tokens['access_token']}"}
    institution_id = _institution_id(client, admin_tokens["access_token"])

    created = client.post(
        f"/api/v1/institutions/{institution_id}/invitations",
        headers=headers,
        json={"email": "cancelled@example.test", "role": "teacher"},
    )
    assert created.status_code == 201
    invitation = created.json()

    pending = client.get(
        f"/api/v1/institutions/{institution_id}/invitations",
        headers=headers,
    )
    assert pending.status_code == 200
    assert [item["invitation_id"] for item in pending.json()] == [invitation["invitation_id"]]

    revoked = client.delete(
        f"/api/v1/institutions/{institution_id}/invitations/{invitation['invitation_id']}",
        headers=headers,
    )
    assert revoked.status_code == 200
    assert revoked.json()["status"] == "revoked"

    pending_after_revoke = client.get(
        f"/api/v1/institutions/{institution_id}/invitations",
        headers=headers,
    )
    assert pending_after_revoke.status_code == 200
    assert pending_after_revoke.json() == []

    audit = client.get(
        f"/api/v1/institutions/{institution_id}/audit-events",
        headers=headers,
    )
    assert audit.status_code == 200
    actions = {event["action"] for event in audit.json()}
    assert "institution.created" in actions
    assert "invitation.created" in actions
    assert "invitation.revoked" in actions
    assert invitation["token"] not in audit.text

    accepted = client.post(
        "/api/v1/auth/invitations/accept",
        json={
            "invitation_token": invitation["token"],
            "email": "cancelled@example.test",
            "full_name": "Cancelled Account",
            "password": "cancelled-long-password",
        },
    )
    assert accepted.status_code == 400


def test_login_throttles_repeated_wrong_passwords(test_client) -> None:
    client, session_factory = test_client
    assert _bootstrap(client).status_code == 201

    for _ in range(4):
        failed = client.post(
            "/api/v1/auth/login",
            json={"email": ADMIN_EMAIL, "password": "incorrect-password"},
        )
        assert failed.status_code == 401

    locked = client.post(
        "/api/v1/auth/login",
        json={"email": ADMIN_EMAIL, "password": "incorrect-password"},
    )
    assert locked.status_code == 429
    assert int(locked.headers["Retry-After"]) > 0

    with session_factory() as db:
        stored_keys = db.scalars(select(AuthLoginAttempt.key_hash)).all()
    assert len(stored_keys) == 2
    assert all(len(key) == 64 for key in stored_keys)
    assert ADMIN_EMAIL not in stored_keys
    assert "testclient" not in stored_keys

    valid_password_while_locked = client.post(
        "/api/v1/auth/login",
        json={"email": ADMIN_EMAIL, "password": ADMIN_PASSWORD},
    )
    assert valid_password_while_locked.status_code == 429


def test_logout_all_revokes_every_active_session(test_client) -> None:
    client, _ = test_client
    bootstrap_tokens = _bootstrap(client).json()
    second_login = client.post(
        "/api/v1/auth/login",
        json={"email": ADMIN_EMAIL, "password": ADMIN_PASSWORD},
    )
    assert second_login.status_code == 200
    second_tokens = second_login.json()

    first_headers = {"Authorization": f"Bearer {bootstrap_tokens['access_token']}"}
    logout_all = client.post("/api/v1/auth/logout-all", headers=first_headers)
    assert logout_all.status_code == 200
    assert logout_all.json()["revoked_sessions"] == 2

    for tokens in (bootstrap_tokens, second_tokens):
        headers = {"Authorization": f"Bearer {tokens['access_token']}"}
        assert client.get("/api/v1/auth/me", headers=headers).status_code == 401
        assert (
            client.post(
                "/api/v1/auth/refresh",
                json={"refresh_token": tokens["refresh_token"]},
            ).status_code
            == 401
        )
