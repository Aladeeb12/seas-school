from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends
from sqlalchemy.orm import Session

from app.core.auth_dependencies import Principal, get_current_principal
from app.core.database import get_db
from app.domain.authorization import get_active_membership

router = APIRouter(prefix="/institutions", tags=["institutions"])


@router.get("/{institution_id}/context")
def institution_context(
    institution_id: UUID,
    principal: Annotated[Principal, Depends(get_current_principal)],
    db: Annotated[Session, Depends(get_db)],
) -> dict[str, str]:
    institution, membership = get_active_membership(db, principal.user_id, institution_id)
    return {
        "institution_id": str(institution.id),
        "institution_name": institution.name,
        "institution_slug": institution.slug,
        "role": membership.role,
    }
