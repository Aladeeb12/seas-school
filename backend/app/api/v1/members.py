import secrets
from datetime import UTC, datetime, timedelta
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, status
from pydantic import BaseModel, Field, field_validator, model_validator
from sqlalchemy import func, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.auth_dependencies import Principal, get_current_principal
from app.core.config import Settings, get_settings
from app.core.database import get_db
from app.core.security import hash_refresh_token
from app.domain.audit import record_institution_event
from app.domain.authorization import require_permission
from app.domain.roles import InstitutionRole
from app.models import AuditEvent, Institution, InstitutionMembership, User, UserInvitation

router = APIRouter(prefix="/institutions", tags=["institution members"])


class CreateInvitationRequest(BaseModel):
    email: str = Field(min_length=5, max_length=320)
    role: InstitutionRole

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: str) -> str:
        normalized = value.strip().lower()
        if "@" not in normalized or "." not in normalized.rsplit("@", 1)[-1]:
            raise ValueError("A valid email address is required.")
        return normalized


class AddExistingMemberRequest(BaseModel):
    email: str = Field(min_length=5, max_length=320)
    role: InstitutionRole

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: str) -> str:
        return value.strip().lower()


class UpdateMembershipRequest(BaseModel):
    role: InstitutionRole | None = None
    status: str | None = Field(default=None, pattern="^(active|inactive)$")

    @model_validator(mode="after")
    def require_change(self) -> "UpdateMembershipRequest":
        if self.role is None and self.status is None:
            raise ValueError("At least one membership field must be supplied.")
        return self


class InvitationResponse(BaseModel):
    invitation_id: UUID
    email: str
    role: InstitutionRole
    token: str
    expires_at: datetime


@router.get("/{institution_id}/members")
def list_members(
    institution_id: UUID,
    principal: Annotated[Principal, Depends(get_current_principal)],
    db: Annotated[Session, Depends(get_db)],
) -> list[dict[str, object]]:
    require_permission(db, principal.user_id, institution_id, "institution.manage")
    rows = db.execute(
        select(InstitutionMembership, User)
        .join(User, User.id == InstitutionMembership.user_id)
        .where(InstitutionMembership.institution_id == institution_id)
        .order_by(User.full_name, User.email)
    ).all()
    return [
        {
            "membership_id": str(membership.id),
            "user_id": str(user.id),
            "email": user.email,
            "full_name": user.full_name,
            "role": membership.role,
            "status": membership.status,
            "created_at": membership.created_at,
        }
        for membership, user in rows
    ]


@router.get("/{institution_id}/audit-events")
def list_audit_events(
    institution_id: UUID,
    principal: Annotated[Principal, Depends(get_current_principal)],
    db: Annotated[Session, Depends(get_db)],
    limit: int = Query(default=50, ge=1, le=100),
) -> list[dict[str, object]]:
    require_permission(db, principal.user_id, institution_id, "institution.manage")
    events = db.scalars(
        select(AuditEvent)
        .where(AuditEvent.institution_id == institution_id)
        .order_by(AuditEvent.created_at.desc(), AuditEvent.id.desc())
        .limit(limit)
    ).all()
    return [
        {
            "event_id": str(event.id),
            "actor_user_id": str(event.actor_user_id) if event.actor_user_id else None,
            "action": event.action,
            "entity_type": event.entity_type,
            "entity_id": event.entity_id,
            "details": event.details,
            "created_at": event.created_at,
        }
        for event in events
    ]


@router.get("/{institution_id}/invitations")
def list_pending_invitations(
    institution_id: UUID,
    principal: Annotated[Principal, Depends(get_current_principal)],
    db: Annotated[Session, Depends(get_db)],
) -> list[dict[str, object]]:
    require_permission(db, principal.user_id, institution_id, "institution.manage")
    now = datetime.now(UTC)
    invitations = db.scalars(
        select(UserInvitation)
        .where(
            UserInvitation.institution_id == institution_id,
            UserInvitation.accepted_at.is_(None),
            UserInvitation.revoked_at.is_(None),
            UserInvitation.expires_at > now,
        )
        .order_by(UserInvitation.created_at.desc())
    ).all()
    return [
        {
            "invitation_id": str(invitation.id),
            "email": invitation.email,
            "role": invitation.role,
            "expires_at": invitation.expires_at,
            "created_at": invitation.created_at,
        }
        for invitation in invitations
    ]


@router.delete("/{institution_id}/invitations/{invitation_id}")
def revoke_invitation(
    institution_id: UUID,
    invitation_id: UUID,
    principal: Annotated[Principal, Depends(get_current_principal)],
    db: Annotated[Session, Depends(get_db)],
) -> dict[str, str]:
    require_permission(db, principal.user_id, institution_id, "institution.manage")
    invitation = db.scalar(
        select(UserInvitation)
        .where(
            UserInvitation.id == invitation_id,
            UserInvitation.institution_id == institution_id,
            UserInvitation.accepted_at.is_(None),
            UserInvitation.revoked_at.is_(None),
        )
        .with_for_update()
    )
    if invitation is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="Pending invitation not found.",
        )
    invitation.revoked_at = datetime.now(UTC)
    record_institution_event(
        db,
        institution_id,
        principal.user_id,
        "invitation.revoked",
        "invitation",
        str(invitation.id),
        {"email": invitation.email},
    )
    db.commit()
    return {"invitation_id": str(invitation.id), "status": "revoked"}


@router.post(
    "/{institution_id}/invitations",
    response_model=InvitationResponse,
    status_code=status.HTTP_201_CREATED,
)
def create_invitation(
    institution_id: UUID,
    payload: CreateInvitationRequest,
    principal: Annotated[Principal, Depends(get_current_principal)],
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> InvitationResponse:
    require_permission(db, principal.user_id, institution_id, "institution.manage")
    if db.scalar(select(User.id).where(User.email == payload.email)) is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="This account already exists. Add it through the existing-member workflow.",
        )

    now = datetime.now(UTC)
    previous = db.scalar(
        select(UserInvitation)
        .where(
            UserInvitation.institution_id == institution_id,
            UserInvitation.email == payload.email,
            UserInvitation.accepted_at.is_(None),
            UserInvitation.revoked_at.is_(None),
        )
        .with_for_update()
    )
    if previous is not None:
        previous_expiry = previous.expires_at
        if previous_expiry.tzinfo is None:
            previous_expiry = previous_expiry.replace(tzinfo=UTC)
        if previous_expiry > now:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="A pending invitation already exists for this email.",
            )
        previous.revoked_at = now

    token = secrets.token_urlsafe(48)
    invitation = UserInvitation(
        institution_id=institution_id,
        email=payload.email,
        role=payload.role.value,
        token_hash=hash_refresh_token(token),
        expires_at=now + timedelta(days=settings.invitation_expiry_days),
        created_by_user_id=principal.user_id,
    )
    try:
        db.add(invitation)
        db.flush()
        record_institution_event(
            db,
            institution_id,
            principal.user_id,
            "invitation.created",
            "invitation",
            str(invitation.id),
            {"email": invitation.email, "role": invitation.role},
        )
        db.commit()
        db.refresh(invitation)
    except IntegrityError:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="An invitation for this email has just been created.",
        ) from None

    # The secret is returned once. Only its hash is persisted in the database.
    return InvitationResponse(
        invitation_id=invitation.id,
        email=invitation.email,
        role=InstitutionRole(invitation.role),
        token=token,
        expires_at=invitation.expires_at,
    )


@router.post("/{institution_id}/members", status_code=status.HTTP_201_CREATED)
def add_existing_member(
    institution_id: UUID,
    payload: AddExistingMemberRequest,
    principal: Annotated[Principal, Depends(get_current_principal)],
    db: Annotated[Session, Depends(get_db)],
) -> dict[str, str]:
    institution = db.scalar(
        select(Institution).where(Institution.id == institution_id).with_for_update()
    )
    if institution is None or not institution.is_active:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Institution not found.")
    require_permission(db, principal.user_id, institution_id, "institution.manage")
    user = db.scalar(select(User).where(User.email == payload.email))
    if user is None:
        raise HTTPException(
            status_code=status.HTTP_404_NOT_FOUND,
            detail="User account not found. Create an invitation for a new account.",
        )
    if not user.is_active:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="This user account is disabled.",
        )

    membership = db.scalar(
        select(InstitutionMembership)
        .where(
            InstitutionMembership.institution_id == institution_id,
            InstitutionMembership.user_id == user.id,
        )
        .with_for_update()
    )
    was_existing = membership is not None
    if membership is not None:
        if membership.status == "active":
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="This user is already an active member of the institution.",
            )
        membership.role = payload.role.value
        membership.status = "active"
    else:
        membership = InstitutionMembership(
            institution_id=institution_id,
            user_id=user.id,
            role=payload.role.value,
            status="active",
        )
        db.add(membership)
    try:
        db.flush()
        record_institution_event(
            db,
            institution_id,
            principal.user_id,
            "member.reactivated" if was_existing else "member.added",
            "membership",
            str(membership.id),
            {"user_id": str(user.id), "role": membership.role},
        )
        db.commit()
        db.refresh(membership)
    except IntegrityError:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="The user is already linked to this institution.",
        ) from None
    return {
        "membership_id": str(membership.id),
        "user_id": str(user.id),
        "role": membership.role,
        "status": membership.status,
    }


@router.patch("/{institution_id}/members/{membership_id}")
def update_member(
    institution_id: UUID,
    membership_id: UUID,
    payload: UpdateMembershipRequest,
    principal: Annotated[Principal, Depends(get_current_principal)],
    db: Annotated[Session, Depends(get_db)],
) -> dict[str, str]:
    institution = db.scalar(
        select(Institution).where(Institution.id == institution_id).with_for_update()
    )
    if institution is None or not institution.is_active:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Institution not found.")
    require_permission(db, principal.user_id, institution_id, "institution.manage")

    membership = db.scalar(
        select(InstitutionMembership)
        .where(
            InstitutionMembership.id == membership_id,
            InstitutionMembership.institution_id == institution_id,
        )
        .with_for_update()
    )
    if membership is None:
        raise HTTPException(status_code=status.HTTP_404_NOT_FOUND, detail="Member not found.")

    next_role = payload.role.value if payload.role is not None else membership.role
    next_status = payload.status if payload.status is not None else membership.status
    removing_active_admin = (
        membership.role == InstitutionRole.INSTITUTION_ADMIN.value
        and membership.status == "active"
        and (next_role != InstitutionRole.INSTITUTION_ADMIN.value or next_status != "active")
    )
    if removing_active_admin:
        active_admins = (
            db.scalar(
                select(func.count())
                .select_from(InstitutionMembership)
                .join(User, User.id == InstitutionMembership.user_id)
                .where(
                    InstitutionMembership.institution_id == institution_id,
                    InstitutionMembership.role == InstitutionRole.INSTITUTION_ADMIN.value,
                    InstitutionMembership.status == "active",
                    User.is_active.is_(True),
                )
            )
            or 0
        )
        if active_admins <= 1:
            raise HTTPException(
                status_code=status.HTTP_409_CONFLICT,
                detail="The final active institution administrator cannot be removed or demoted.",
            )

    previous_role = membership.role
    previous_status = membership.status
    membership.role = next_role
    membership.status = next_status
    record_institution_event(
        db,
        institution_id,
        principal.user_id,
        "member.updated",
        "membership",
        str(membership.id),
        {
            "previous_role": previous_role,
            "role": membership.role,
            "previous_status": previous_status,
            "status": membership.status,
        },
    )
    db.commit()
    return {
        "membership_id": str(membership.id),
        "role": membership.role,
        "status": membership.status,
    }
