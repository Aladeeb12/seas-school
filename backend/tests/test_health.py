from fastapi.testclient import TestClient

from app.api.v1 import health as health_module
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


def test_readiness_reports_database_unavailable(monkeypatch) -> None:
    def fail_connection() -> None:
        raise OSError("database is offline")

    monkeypatch.setattr(health_module, "check_database_connection", fail_connection)
    response = client.get("/api/v1/ready")
    assert response.status_code == 503
    assert response.json()["detail"] == "Database is unavailable."


def test_readiness_reports_database_connected(monkeypatch) -> None:
    monkeypatch.setattr(health_module, "check_database_connection", lambda: None)
    response = client.get("/api/v1/ready")
    assert response.status_code == 200
    assert response.json() == {"status": "ready", "database": "connected"}
