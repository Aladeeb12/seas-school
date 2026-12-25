import hmac
import secrets
from datetime import UTC, datetime, timedelta
from typing import Annotated
from uuid import UUID

from fastapi import APIRouter, Depends, Header, HTTPException, Request, status
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import select, update
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.auth_dependencies import Principal, get_current_principal
from app.core.config import Settings, get_settings
from app.core.database import get_db
from app.domain.audit import record_institution_event
from app.core.security import (
    create_access_token,
    hash_login_key,
    hash_password,
    hash_refresh_token,
    verify_password,
)
from app.models import (
    AuthLoginAttempt,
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
        record_institution_event(
            db,
            institution.id,
            user.id,
            "institution.created",
            "institution",
            str(institution.id),
            {"name": institution.name, "slug": institution.slug},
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
        record_institution_event(
            db,
            invitation.institution_id,
            user.id,
            "invitation.accepted",
            "membership",
            str(invitation.id),
            {"email": user.email, "role": invitation.role},
        )
        tokens = _issue_session(db, user, settings)
        db.commit()
        return tokens
    except IntegrityError:
        db.rollback()
        raise HTTPException(
            status_code=status.HTTP_409_CONFLICT,
            detail="The invitation was already accepted or the user account already exists.",
        ) from None


def _get_or_create_login_attempt(
    db: Session,
    key_hash: str,
    now: datetime,
) -> AuthLoginAttempt:
    attempt = db.scalar(
        select(AuthLoginAttempt).where(AuthLoginAttempt.key_hash == key_hash).with_for_update()
    )
    if attempt is not None:
        return attempt

    candidate = AuthLoginAttempt(
        key_hash=key_hash,
        failed_attempts=0,
        window_started_at=now,
        updated_at=now,
    )
    try:
        with db.begin_nested():
            db.add(candidate)
            db.flush()
        return candidate
    except IntegrityError:
        # A parallel first request may have created the same rate-limit row.
        attempt = db.scalar(
            select(AuthLoginAttempt).where(AuthLoginAttempt.key_hash == key_hash).with_for_update()
        )
        if attempt is None:
            raise HTTPException(
                status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
                detail="Login protection is temporarily unavailable.",
            ) from None
        return attempt


@router.post("/login", response_model=TokenResponse)
def login(
    payload: LoginRequest,
    request: Request,
    db: Annotated[Session, Depends(get_db)],
    settings: Annotated[Settings, Depends(get_settings)],
) -> TokenResponse:
    now = datetime.now(UTC)
    remote_address = request.client.host if request.client is not None else "unknown"
    # Separate email and source-address buckets prevent simple IP rotation and
    # prevent a single email from being attacked from many addresses.
    keys = sorted(
        (
            (
                hash_login_key(f"login-email:{payload.email}", settings.jwt_secret),
                settings.login_max_attempts,
            ),
            (
                hash_login_key(f"login-ip:{remote_address}", settings.jwt_secret),
                settings.login_ip_max_attempts,
            ),
        )
    )
    attempts: list[tuple[AuthLoginAttempt, int]] = []
    retry_after_values: list[int] = []

    for key_hash, max_attempts in keys:
        attempt = _get_or_create_login_attempt(db, key_hash, now)
        window_start = attempt.window_started_at
        if window_start.tzinfo is None:
            window_start = window_start.replace(tzinfo=UTC)
        locked_until = attempt.locked_until
        if locked_until is not None and locked_until.tzinfo is None:
            locked_until = locked_until.replace(tzinfo=UTC)

        if locked_until is not None and locked_until > now:
            retry_after_values.append(max(1, int((locked_until - now).total_seconds())))
        elif (now - window_start) >= timedelta(
            minutes=settings.login_window_minutes
        ) or locked_until is not None:
            attempt.failed_attempts = 0
            attempt.window_started_at = now
            attempt.locked_until = None

        attempts.append((attempt, max_attempts))

    if retry_after_values:
        retry_after = max(retry_after_values)
        raise HTTPException(
            status_code=status.HTTP_429_TOO_MANY_REQUESTS,
            detail="Too many failed login attempts. Try again later.",
            headers={"Retry-After": str(retry_after)},
        )

    user = db.scalar(select(User).where(User.email == payload.email))
    if (
        user is None
        or not user.is_active
        or not verify_password(payload.password, user.password_hash)
    ):
        locked_for: list[int] = []
        for attempt, max_attempts in attempts:
            attempt.failed_attempts += 1
            attempt.updated_at = now
            if attempt.failed_attempts >= max_attempts:
                attempt.locked_until = now + timedelta(minutes=settings.login_lock_minutes)
                locked_for.append(settings.login_lock_minutes * 60)
        db.commit()
        if locked_for:
            retry_after = max(locked_for)
            raise HTTPException(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                detail="Too many failed login attempts. Try again later.",
                headers={"Retry-After": str(retry_after)},
            )
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Invalid email or password.",
            headers={"WWW-Authenticate": "Bearer"},
        )

    for attempt, _ in attempts:
        attempt.failed_attempts = 0
        attempt.window_started_at = now
        attempt.locked_until = None
        attempt.updated_at = now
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


@router.post("/logout-all")
def logout_all(
    principal: Annotated[Principal, Depends(get_current_principal)],
    db: Annotated[Session, Depends(get_db)],
) -> dict[str, int | str]:
    result = db.execute(
        update(AuthSession)
        .where(
            AuthSession.user_id == principal.user_id,
            AuthSession.revoked_at.is_(None),
        )
        .values(revoked_at=datetime.now(UTC))
    )
    db.commit()
    return {"status": "logged_out", "revoked_sessions": result.rowcount or 0}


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
