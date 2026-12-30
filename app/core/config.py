from pydantic_settings import BaseSettings
class Settings(BaseSettings):
    DATABASE_URL: str
    REDIS_URL: str | None = None
    SECRET_KEY: str
    VAPID_PUBLIC_KEY: str
    VAPID_PRIVATE_KEY: str
    APP_SLUG: str = "chat-app"
    ALLOWED_ORIGINS: str = "*"
    SMTP_HOST: str = "localhost"
    SMTP_PORT: int = 587
    SMTP_USER: str = ""
    SMTP_PASSWORD: str = ""
    SUPPORT_EMAIL: str = ""
    class Config:
        env_file = ".env"
settings = Settings()
