from collections.abc import Generator
from uuid import UUID, uuid4

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, select
from sqlalchemy.orm import Session, sessionmaker
from sqlalchemy.pool import StaticPool

from app.core.config import Settings, get_settings
from app.core.database import get_db
from app.main import create_app
from app.models import Base, InstitutionMembership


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
