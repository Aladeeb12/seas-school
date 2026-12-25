from datetime import UTC, datetime, timedelta
from hashlib import sha256
from hmac import new as hmac_new
from uuid import UUID

import jwt
from pwdlib import PasswordHash

from app.core.config import Settings

_password_hash = PasswordHash.recommended()
_ALGORITHM = "HS256"


def hash_password(password: str) -> str:
    return _password_hash.hash(password)


def verify_password(password: str, password_hash: str) -> bool:
    try:
        return _password_hash.verify(password, password_hash)
    except (ValueError, TypeError):
        return False


def hash_refresh_token(token: str) -> str:
    return sha256(token.encode("utf-8")).hexdigest()


def hash_login_key(value: str, secret: str) -> str:
    return hmac_new(
        secret.encode("utf-8"),
        value.encode("utf-8"),
        "sha256",
    ).hexdigest()


def create_access_token(
    user_id: UUID,
    session_id: UUID,
    settings: Settings,
    *,
    now: datetime | None = None,
) -> str:
    issued_at = now or datetime.now(UTC)
    expires_at = issued_at + timedelta(minutes=settings.access_token_minutes)
    return jwt.encode(
        {
            "sub": str(user_id),
            "sid": str(session_id),
            "iat": issued_at,
            "exp": expires_at,
            "iss": settings.jwt_issuer,
            "typ": "access",
        },
        settings.jwt_secret,
        algorithm=_ALGORITHM,
    )


def decode_access_token(token: str, settings: Settings) -> dict[str, object]:
    claims = jwt.decode(
        token,
        settings.jwt_secret,
        algorithms=[_ALGORITHM],
        issuer=settings.jwt_issuer,
        options={"require": ["sub", "sid", "iat", "exp", "iss", "typ"]},
    )
    if claims.get("typ") != "access":
        raise jwt.InvalidTokenError("Incorrect token type.")
    return claims
