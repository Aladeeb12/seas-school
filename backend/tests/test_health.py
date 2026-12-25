from fastapi.testclient import TestClient

from app.main import create_app

client = TestClient(create_app())


def test_root_identifies_service() -> None:
    response = client.get("/")
    assert response.status_code == 200
    assert response.json()["service"] == "SEAS School API"


def test_liveness_probe() -> None:
    response = client.get("/api/v1/health")
    assert response.status_code == 200
    assert response.json()["status"] == "ok"


def test_readiness_fails_closed_until_database_check_exists() -> None:
    response = client.get("/api/v1/ready")
    assert response.status_code == 503
