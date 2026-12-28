from functools import lru_cache
from typing import Literal

from pydantic import EmailStr, Field, SecretStr, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

DEV_DATABASE_URL = "postgresql+asyncpg://familymed:familymed@localhost:5432/familymed"
DEV_JWT_SECRET = "change-me-in-local-env"


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_file="../.env",
        env_prefix="FAMILYMED_",
        extra="ignore",
    )

    env: Literal["development", "test", "staging", "production"] = "development"
    database_url: str = DEV_DATABASE_URL
    jwt_secret: str = DEV_JWT_SECRET
    jwt_algorithm: str = "HS256"
    access_token_minutes: int = 15
    refresh_token_days: int = 30
    cors_origins: str = "http://localhost:3000"
    support_email: EmailStr | None = None
    # Public OAuth client identifier (not a client secret); unset disables Google sign-in.
    google_web_client_id: str = ""

    # Prescription photos: "local" writes to disk (development); "database" stores bytes
    # in prescription_images (free-tier beta without a persistent disk).
    prescription_storage: Literal["local", "database"] = "local"
    prescription_local_dir: str = "storage/prescriptions"
    # FamilyMed's own reading model (infra/server). Used before any outside provider.
    reader_url: str = ""
    # Cloud (vision) extraction is unavailable unless a key is configured.
    anthropic_api_key: SecretStr | None = None
    extraction_model: str = "claude-opus-5-6"
    cloud_extraction_daily_limit: int = Field(default=20, ge=0, le=1000)
    # Everyone together, so made-up accounts cannot run up the bill.
    cloud_extraction_total_daily_limit: int = Field(default=100, ge=0, le=100_000)

    @property
    def cors_origin_list(self) -> list[str]:
        return [origin.strip() for origin in self.cors_origins.split(",") if origin.strip()]

    @model_validator(mode="after")
    def reject_development_values_outside_dev(self) -> "Settings":
        # Managed Postgres providers (including Render) expose the standard
        # postgresql:// connection string. Runtime SQLAlchemy requires asyncpg.
        if self.database_url.startswith("postgres://"):
            self.database_url = "postgresql+asyncpg://" + self.database_url[len("postgres://") :]
        elif self.database_url.startswith("postgresql://"):
            self.database_url = (
                "postgresql+asyncpg://" + self.database_url[len("postgresql://") :]
            )
        if self.env in {"staging", "production"}:
            if len(self.jwt_secret) < 32 or self.jwt_secret == DEV_JWT_SECRET:
                raise ValueError("FAMILYMED_JWT_SECRET must be a unique 32+ character secret")
            if self.database_url == DEV_DATABASE_URL:
                raise ValueError("FAMILYMED_DATABASE_URL must be explicitly configured")
            if not self.database_url.startswith("postgresql+asyncpg://"):
                raise ValueError("FAMILYMED_DATABASE_URL must be a PostgreSQL URL")
        if self.env == "production" and self.support_email is None:
            raise ValueError("FAMILYMED_SUPPORT_EMAIL is required for public support and deletion")
        return self


@lru_cache
def get_settings() -> Settings:
    return Settings()
