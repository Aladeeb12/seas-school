from uuid import UUID

from fastapi import HTTPException, status
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.domain.roles import InstitutionRole, role_allows
from app.models import Institution, InstitutionMembership


def get_active_membership(
    db: Session,
    user_id: UUID,
    institution_id: UUID,
) -> tuple[Institution, InstitutionMembership]:
    row = db.execute(
        select(Institution, InstitutionMembership)
        .join(
            InstitutionMembership,
            InstitutionMembership.institution_id == Institution.id,
        )
        .where(
            Institution.id == institution_id,
            Institution.is_active.is_(True),
            InstitutionMembership.user_id == user_id,
            InstitutionMembership.status == "active",
        )
    ).first()
    if row is None:
        # Do not reveal whether an institution exists to an unrelated account.
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Institution not found.")
    return row[0], row[1]


def require_permission(
    db: Session,
    user_id: UUID,
    institution_id: UUID,
    permission: str,
) -> InstitutionMembership:
    _, membership = get_active_membership(db, user_id, institution_id)
    try:
        role = InstitutionRole(membership.role)
    except ValueError:
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Permission denied.",
        ) from None
    if not role_allows(role, permission):
        raise HTTPException(
            status_code=status.HTTP_403_FORBIDDEN,
            detail="Permission denied.",
        )
    return membership
