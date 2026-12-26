"""Configuration lue dans les variables d'environnement (voir README)."""

import os
from dataclasses import dataclass


@dataclass(frozen=True)
class Settings:
    db_host: str = os.getenv("DB_HOST", "localhost")
    db_port: int = int(os.getenv("DB_PORT", "5432"))
    db_name: str = os.getenv("DB_NAME", "inventory")
    db_user: str = os.getenv("DB_USER", "inventory")
    db_password: str = os.getenv("DB_PASSWORD", "")
    dapr_url: str = f"http://localhost:{os.getenv('DAPR_HTTP_PORT', '3500')}"
    state_store: str = os.getenv("STATE_STORE_NAME", "inventory-statestore")
    state_ttl_seconds: int = int(os.getenv("STATE_TTL_SECONDS", "3600"))
    log_level: str = os.getenv("LOG_LEVEL", "INFO")


settings = Settings()
