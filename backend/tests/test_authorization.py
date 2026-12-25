from uuid import uuid4

import pytest
from fastapi import HTTPException
from sqlalchemy import create_engine
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from app.domain.authorization import get_active_membership, require_permission
from app.models import Base, Institution, InstitutionMembership, User


@pytest.fixture
def authorization_data():
    engine = create_engine(
        "sqlite+pysqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    Base.metadata.create_all(engine)
    with Session(engine) as db:
        user = User(
            email="manager@example.test",
            full_name="Test Manager",
            password_hash="unused-in-this-test",
        )
        institution = Institution(name="Test Institution", slug="test-institution")
        db.add_all([user, institution])
        db.flush()
        membership = InstitutionMembership(
            institution_id=institution.id,
            user_id=user.id,
            role="institution_admin",
            status="active",
        )
        db.add(membership)
        db.commit()
        yield db, user, institution, membership
    engine.dispose()


def test_membership_is_required_for_tenant_context(authorization_data) -> None:
    db, user, institution, membership = authorization_data
    assert get_active_membership(db, user.id, institution.id)[1].id == membership.id
    with pytest.raises(HTTPException) as error:
        get_active_membership(db, user.id, uuid4())
    assert error.value.status_code == 404


def test_role_permission_is_checked_within_the_institution(authorization_data) -> None:
    db, user, institution, membership = authorization_data
    assert (
        require_permission(db, user.id, institution.id, "students.manage").id
        == membership.id
    )
    membership.role = "guardian"
    db.flush()
    with pytest.raises(HTTPException) as error:
        require_permission(db, user.id, institution.id, "students.manage")
    assert error.value.status_code == 403
