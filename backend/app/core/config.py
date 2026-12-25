from functools import lru_cache

from pydantic import model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    service_name: str = "SEAS School API"
    environment: str = "development"
    api_prefix: str = "/api/v1"
    database_url: str = "postgresql+psycopg://seas:seas_dev_only@localhost:5432/seas_school"
    jwt_secret: str = "development-only-change-before-production-000000000000"
    jwt_issuer: str = "seas-school-self-hosted"
    access_token_minutes: int = 30
    refresh_token_days: int = 30
    invitation_expiry_days: int = 7
    login_max_attempts: int = 5
    login_ip_max_attempts: int = 25
    login_window_minutes: int = 15
    login_lock_minutes: int = 15
    bootstrap_token: str = ""

    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    @model_validator(mode="after")
    def validate_production_secrets(self) -> "Settings":
        if self.environment.lower() == "production":
            if len(self.jwt_secret) < 48 or self.jwt_secret.startswith("development-only-"):
                raise ValueError("JWT_SECRET must be a unique secret with at least 48 characters.")
            if self.access_token_minutes < 5 or self.access_token_minutes > 60:
                raise ValueError("ACCESS_TOKEN_MINUTES must be between 5 and 60 in production.")
        if (
            self.access_token_minutes < 1
            or self.refresh_token_days < 1
            or self.invitation_expiry_days < 1
            or self.login_max_attempts < 1
            or self.login_ip_max_attempts < 1
            or self.login_window_minutes < 1
            or self.login_lock_minutes < 1
        ):
            raise ValueError("Token, invitation and login-throttle settings must be positive.")
        return self


@lru_cache
def get_settings() -> Settings:
    return Settings()
