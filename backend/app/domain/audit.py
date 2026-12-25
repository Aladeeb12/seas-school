from typing import Any
from uuid import UUID

from sqlalchemy.orm import Session

from app.models import AuditEvent


def record_institution_event(
    db: Session,
    institution_id: UUID,
    actor_user_id: UUID | None,
    action: str,
    entity_type: str,
    entity_id: str,
    details: dict[str, Any] | None = None,
) -> None:
    """Stage an audit event in the caller's transaction.

    Callers commit the business change and audit event together. Secrets such
    as passwords, access tokens, refresh tokens and invitation tokens must
    never be included in details.
    """
    db.add(
        AuditEvent(
            institution_id=institution_id,
            actor_user_id=actor_user_id,
            action=action,
            entity_type=entity_type,
            entity_id=entity_id,
            details=details or {},
        )
    )
