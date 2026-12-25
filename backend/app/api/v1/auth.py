import hmac
import secrets
from datetime import UTC, datetime, timedelta
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, status
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.auth_dependencies import Principal, get_current_principal
from app.core.config import Settings, get_settings
from app.core.database import get_db
from app.core.security import (
    create_access_token,
    hash_password,
    hash_refresh_token,
    verify_password,
)
from app.models import (
    AuthSession,
    BootstrapState,
    Institution,
    InstitutionMembership,
    User,
    UserInvitation,
)

router = APIRouter(prefix="/auth", tags=["authentication"])


class BootstrapRequest(BaseModel):
    institution_name: str = Field(min_length=2, max_length=180)
    institution_slug: str = Field(pattern=r"^[a-z0-9](?:[a-z0-9-]{0,78}[a-z0-9])?$")
    admin_email: str = Field(min_length=5, max_length=320)
    admin_full_name: str = Field(min_length=2, max_length=160)
    password: str = Field(min_length=12, max_length=128)

    @field_validator("admin_email")
    @classmethod
    def normalize_email(cls, value: str) -> str:
        normalized = value.strip().lower()
        if "@" not in normalized or "." not in normalized.rsplit("@", 1)[-1]:
            raise ValueError("A valid email address is required.")
        return normalized


class LoginRequest(BaseModel):
    email: str = Field(min_length=5, max_length=320)
    password: str = Field(min_length=1, max_length=128)

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: str) -> str:
        return value.strip().lower()


class RefreshRequest(BaseModel):
    refresh_token: str = Field(min_length=32, max_length=256)


class AcceptInvitationRequest(BaseModel):
    invitation_token: str = Field(min_length=32, max_length=256)
    email: str = Field(min_length=5, max_length=320)
    full_name: str = Field(min_length=2, max_length=160)
    password: str = Field(min_length=12, max_length=128)

    @field_validator("email")
    @classmethod
    def normalize_email(cls, value: str) -> str:
        normalized = value.strip().lower()
        if "@" not in normalized or "." not in normalized.rsplit("@", 1)[-1]:
            raise ValueError("A valid email address is required.")
        return normalized

    @field_validator("full_name")
    @classmethod
    def normalize_full_name(cls, value: str) -> str:
        normalized = value.strip()
        if len(normalized) < 2:
            raise ValueError("Full name must contain at least two characters.")
        return normalized


class TokenResponse(BaseModel):
    access_token: str
    refresh_token: str
    token_type: str = "bearer"
    expires_in: int
    user_id: UUID


def _issue_session(
    db: Session,
    user: User,
    settings: Settings,
) -> TokenResponse:
    now = datetime.now(UTC)
    refresh_token = secrets.token_urlsafe(48)
    auth_session = AuthSession(
        user_id=user.id,
        refresh_token_hash=hash_refresh_token(refresh_token),
        expires_at=now + timedelta(days=settings.refresh_token_days),
    )
    db.add(auth_session)
    db.flush()
    return TokenResponse(
        access_token=create_access_token(user.id, auth_session.id, settings, now=now),
        refresh_token=refresh_token,
        expires_in=settings.access_token_minutes * 60,
        user_id=user.id,
    )


@router.post("/bootstrap", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
def bootstrap(
    payload: BootstrapRequest,
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
    supplied_token: Annotated[str | None, Header(alias="X-Bootstrap-Token")] = None,
) -> TokenResponse:
    expected = settings.bootstrap_token
    if len(expected) < 32:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Initial setup is disabled until a secure bootstrap token is configured.",
        )
    if supplied_token is None or not hmac.compare_digest(supplied_token, expected):
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="Invalid setup token.")

    state = db.scalar(select(BootstrapState).where(BootstrapState.id == 1).with_for_update())
    if state is None:
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="Database is not initialized.",
        )
    if state.completed:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="Initial setup has already been completed.",
        )

    user = User(
        email=payload.admin_email,
        full_name=payload.admin_full_name.strip(),
        password_hash=hash_password(payload.password),
    )
    institution = Institution(
        name=payload.institution_name.strip(),
        slug=payload.institution_slug,
    )
    try:
        db.add_all([user, institution])
        db.flush()
        db.add(
            InstitutionMembership(
                institution_id=institution.id,
                user_id=user.id,
                role="institution_admin",
                status="active",
            )
        )
        state.completed = True
        state.completed_at = datetime.now(UTC)
        tokens = _issue_session(db, user, settings)
        db.commit()
        return tokens
    except IntegrityError:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="The initial administrator or institution already exists.",
        ) from None


@router.post(
    "/invitations/accept",
    response_model=TokenResponse,
    status_code=status.HTTP_201_CREATED,
)
def accept_invitation(
    payload: AcceptInvitationRequest,
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> TokenResponse:
    now = datetime.now(UTC)
    invitation = db.scalar(
        select(UserInvitation)
        .where(
            UserInvitation.token_hash == hash_refresh_token(payload.invitation_token),
            UserInvitation.accepted_at.is_(None),
            UserInvitation.revoked_at.is_(None),
        )
        .with_for_update()
    )
    invalid_invitation = HTTPException(
        status_code=status.HTTP_400_BAD_REQUEST,
        detail="Invitation is invalid, expired, or does not match this email.",
    )
    if invitation is None:
        raise invalid_invitation

    expiry = invitation.expires_at
    if expiry.tzinfo is None:
        expiry = expiry.replace(tzinfo=UTC)
    if expiry <= now or invitation.email != payload.email:
        raise invalid_invitation

    if db.scalar(select(User.id).where(User.email == payload.email)) is not None:
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail=(
                "An account with this email already exists. "
                "Ask the institution administrator to add it."
            ),
        )

    user = User(
        email=payload.email,
        full_name=payload.full_name,
        password_hash=hash_password(payload.password),
    )
    try:
        db.add(user)
        db.flush()
        db.add(
            InstitutionMembership(
                institution_id=invitation.institution_id,
                user_id=user.id,
                role=invitation.role,
                status="active",
            )
        )
        invitation.accepted_at = now
        tokens = _issue_session(db, user, settings)
        db.commit()
        return tokens
    except IntegrityError:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="The invitation was already accepted or the user account already exists.",
        ) from None


@router.post("/login", response_model=TokenResponse)
def login(
    payload: LoginRequest,
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> TokenResponse:
    user = db.scalar(select(User).where(User.email == payload.email))
    if (
        user is None
        or not user.is_active
        or not verify_password(payload.password, user.password_hash)
    ):
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email or password.",
            headers={"WWW-Authenticate": "Bearer"},
        )
    tokens = _issue_session(db, user, settings)
    db.commit()
    return tokens


@router.post("/refresh", response_model=TokenResponse)
def refresh(
    payload: RefreshRequest,
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> TokenResponse:
    now = datetime.now(UTC)
    auth_session = db.scalar(
        select(AuthSession)
        .where(
            AuthSession.refresh_token_hash == hash_refresh_token(payload.refresh_token),
            AuthSession.revoked_at.is_(None),
            AuthSession.expires_at > now,
        )
        .with_for_update()
    )
    if auth_session is None:
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid refresh token.",
        )
    user = db.get(User, auth_session.user_id)
    if user is None or not user.is_active:
        auth_session.revoked_at = now
        db.commit()
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid refresh token.",
        )

    new_refresh_token = secrets.token_urlsafe(48)
    auth_session.refresh_token_hash = hash_refresh_token(new_refresh_token)
    auth_session.expires_at = now + timedelta(days=settings.refresh_token_days)
    auth_session.last_rotated_at = now
    db.commit()
    return TokenResponse(
        access_token=create_access_token(user.id, auth_session.id, settings, now=now),
        refresh_token=new_refresh_token,
        expires_in=settings.access_token_minutes * 60,
        user_id=user.id,
    )


@router.post("/logout")
def logout(
    principal: Annotated[Principal, Depends(get_current_principal)],
    db: Annotated[Session, Depends(get_db)],
) -> dict[str, str]:
    auth_session = db.get(AuthSession, principal.session_id)
    if auth_session is not None and auth_session.revoked_at is None:
        auth_session.revoked_at = datetime.now(UTC)
        db.commit()
    return {"status": "logged_out"}


@router.get("/me")
def current_user(
    principal: Annotated[Principal, Depends(get_current_principal)],
    db: Annotated[Session, Depends(get_db)],
) -> dict[str, object]:
    user = db.get(User, principal.user_id)
    memberships = db.scalars(
        select(InstitutionMembership).where(
            InstitutionMembership.user_id == principal.user_id,
            InstitutionMembership.status == "active",
        )
    ).all()
    return {
        "id": str(user.id),
        "email": user.email,
        "full_name": user.full_name,
        "memberships": [
            {"institution_id": str(item.institution_id), "role": item.role} for item in memberships
        ],
    }
