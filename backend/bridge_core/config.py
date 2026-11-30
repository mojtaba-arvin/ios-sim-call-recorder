"""Environment configuration helpers shared by API and worker entry points."""
from __future__ import annotations

import json
import os
from urllib.parse import quote


def database_url_from_env() -> str:
    direct = os.environ.get("DATABASE_URL", "").strip()
    if direct:
        return direct
    required = ("DATABASE_HOST", "DATABASE_PORT", "DATABASE_NAME", "DATABASE_USER", "DATABASE_PASSWORD")
    values = {key: os.environ.get(key, "").strip() for key in required}
    missing = [key for key, value in values.items() if not value]
    if missing:
        raise RuntimeError("database connection settings are incomplete")
    return (
        f"postgresql://{quote(values['DATABASE_USER'], safe='')}:"
        f"{quote(values['DATABASE_PASSWORD'], safe='')}@"
        f"{values['DATABASE_HOST']}:{values['DATABASE_PORT']}/"
        f"{quote(values['DATABASE_NAME'], safe='')}?sslmode=require"
    )


def bounded_float_from_env(
    name: str,
    default: float,
    *,
    minimum: float,
    maximum: float,
) -> float:
    """Read a bounded numeric runtime setting without leaking its value."""
    raw = os.environ.get(name, "").strip()
    if not raw:
        value = default
    else:
        try:
            value = float(raw)
        except ValueError:
            raise RuntimeError(f"{name} must be numeric") from None
    if not minimum <= value <= maximum:
        raise RuntimeError(f"{name} must be between {minimum:g} and {maximum:g}")
    return value



def twilio_auth_tokens_from_env() -> tuple[str, ...]:
    """Read one or more webhook signing tokens without exposing their values."""
    raw = os.environ.get("TWILIO_AUTH_TOKENS_JSON", "").strip()
    if not raw:
        legacy = os.environ.get("TWILIO_AUTH_TOKEN", "").strip()
        if legacy:
            return (legacy,)
        raise RuntimeError(
            "TWILIO_AUTH_TOKENS_JSON or TWILIO_AUTH_TOKEN must be injected by the secret manager"
        )
    try:
        values = json.loads(raw)
    except json.JSONDecodeError:
        raise RuntimeError("TWILIO_AUTH_TOKENS_JSON must be a JSON array") from None
    if (
        not isinstance(values, list)
        or not values
        or len(values) > 2
        or any(not isinstance(value, str) or not value.strip() for value in values)
    ):
        raise RuntimeError("TWILIO_AUTH_TOKENS_JSON must contain one or two non-empty strings")
    tokens = tuple(value.strip() for value in values)
    if len(set(tokens)) != len(tokens):
        raise RuntimeError("TWILIO_AUTH_TOKENS_JSON must not contain duplicate tokens")
    return tokens



def twilio_api_credentials_from_env() -> tuple[str, str]:
    """Require a dedicated API Key pair for provider REST requests."""
    api_key = os.environ.get("TWILIO_API_KEY", "").strip()
    api_secret = os.environ.get("TWILIO_API_SECRET", "").strip()
    if not api_key or not api_secret:
        raise RuntimeError(
            "TWILIO_API_KEY and TWILIO_API_SECRET must be injected by the secret manager"
        )
    return api_key, api_secret
