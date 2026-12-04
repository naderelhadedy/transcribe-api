"""App settings."""

from functools import lru_cache

from pydantic_settings import BaseSettings


class Settings(BaseSettings):
    auth0_domain: str = "dev-de5a0qyozcpgq4s1.us.auth0.com"
    auth0_audience: str = "https://transcribe-api"
    # Must match --model in docker/vllm/compose.yaml.
    vllm_model: str = "CohereLabs/cohere-transcribe-arabic-07-2026"
    # Set by docker/app/compose.yaml; the default suits a local Redis.
    redis_url: str = "redis://localhost:6379/0"
    rate_limit_per_minute: int = 3


@lru_cache
def get_settings() -> Settings:
    return Settings()
