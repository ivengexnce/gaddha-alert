"""Environment-driven settings for Gaddha Alert API (no hardcoded secrets)."""
from __future__ import annotations

import os
import pathlib
import secrets
from dataclasses import dataclass


def _load_dotenv() -> None:
    """Load web/backend/.env if present without overriding real env vars."""
    env_path = pathlib.Path(__file__).resolve().parent.parent / ".env"
    if not env_path.is_file():
        return
    for raw_line in env_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, val = line.split("=", 1)
        key = key.strip()
        val = val.strip().strip('"').strip("'")
        if key:
            os.environ.setdefault(key, val)


def _parse_bool(value: str | None, default: bool = False) -> bool:
    if value is None:
        return default
    return value.strip().lower() in {"1", "true", "yes", "on"}


@dataclass(frozen=True)
class Settings:
    database_url: str
    jwt_secret_key: str
    jwt_expire_minutes: int
    merge_radius_m: float
    max_confirm_gps_acc_m: float
    allowed_origins: list[str]
    allow_sample_seed: bool
    is_ephemeral_secret: bool
    auto_map_match: bool = False
    trust_client_blur: bool = False


def load_settings() -> Settings:
    _load_dotenv()
    raw_secret = os.getenv("JWT_SECRET_KEY", "").strip()
    is_ephemeral = False
    if not raw_secret:
        # Safe random per-process fallback for local dev/tests; warns in /health.
        raw_secret = secrets.token_urlsafe(48)
        is_ephemeral = True

    origins = [
        o.strip()
        for o in os.getenv(
            "ALLOWED_ORIGINS",
            "http://localhost:5173,http://127.0.0.1:5173,http://localhost:5174,http://127.0.0.1:5174",
        ).split(",")
        if o.strip()
    ]

    return Settings(
        database_url=os.getenv("DATABASE_URL", "sqlite:///./data/gaddha_dev.sqlite"),
        jwt_secret_key=raw_secret,
        jwt_expire_minutes=int(os.getenv("JWT_EXPIRE_MINUTES", "60")),
        merge_radius_m=float(os.getenv("MERGE_RADIUS_M", "10")),
        max_confirm_gps_acc_m=float(os.getenv("MAX_CONFIRM_GPS_ACC_M", "30")),
        allowed_origins=origins,
        allow_sample_seed=_parse_bool(os.getenv("ALLOW_SAMPLE_SEED"), False),
        is_ephemeral_secret=is_ephemeral,
        auto_map_match=_parse_bool(os.getenv("AUTO_MAP_MATCH"), False),
        trust_client_blur=_parse_bool(os.getenv("ALLOW_TRUST_ON_DEVICE_BLUR"), False),
    )
