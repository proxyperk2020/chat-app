from pydantic import model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    ENV: str = "development"
    DATABASE_URL: str = "mysql+pymysql://chatapp_user:chatapp_password@localhost/chatapp_db"
    REDIS_URL: str | None = None
    SECRET_KEY: str = "dev-insecure-change-me"
    COOKIE_SECURE: bool = False
    VAPID_PUBLIC_KEY: str = ""
    VAPID_PRIVATE_KEY: str = ""
    APP_SLUG: str = "chat-app"
    ALLOWED_ORIGINS: str = "*"
    SMTP_HOST: str = "localhost"
    SMTP_PORT: int = 587
    SMTP_USER: str = ""
    SMTP_PASSWORD: str = ""
    SUPPORT_EMAIL: str = ""

    @model_validator(mode="after")
    def _production_guard(self):
        if self.ENV == "production":
            if self.SECRET_KEY in ("dev-insecure-change-me", "dev-secret-key-change-in-production"):
                raise ValueError("SECRET_KEY must be a strong random value in production")
            if not self.COOKIE_SECURE:
                raise ValueError("COOKIE_SECURE must be true in production (HTTPS)")
        return self


settings = Settings()
