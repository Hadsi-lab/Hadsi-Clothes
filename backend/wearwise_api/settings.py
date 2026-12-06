"""Server settings, all from environment variables."""

from __future__ import annotations

import os
from dataclasses import dataclass, field


def _list(name: str) -> list[str]:
    return [v.strip() for v in os.environ.get(name, "").split(",") if v.strip()]


@dataclass(frozen=True)
class Settings:
    # Which model service tags photos: "openai" or "anthropic".
    ai_provider: str = field(default_factory=lambda: os.environ.get("WEARWISE_AI_PROVIDER", "openai"))
    openai_model: str = field(default_factory=lambda: os.environ.get("WEARWISE_OPENAI_MODEL", "gpt-5.4-mini"))
    anthropic_model: str = field(default_factory=lambda: os.environ.get("WEARWISE_ANTHROPIC_MODEL", "claude-opus-5-5"))
    anthropic_effort: str = field(default_factory=lambda: os.environ.get("WEARWISE_ANTHROPIC_EFFORT", "low"))

    # OAuth client IDs whose Google tokens are accepted (web, iOS, Android). Empty = any Google token.
    google_client_ids: list[str] = field(default_factory=lambda: _list("WEARWISE_GOOGLE_CLIENT_IDS"))

    # Try-on pictures ("Show on me"): image model, quality, and pictures per user per UTC day.
    tryon_model: str = field(default_factory=lambda: os.environ.get("WEARWISE_TRYON_MODEL", "gpt-image-2"))
    tryon_quality: str = field(default_factory=lambda: os.environ.get("WEARWISE_TRYON_QUALITY", "medium"))
    daily_tryon_limit: int = field(default_factory=lambda: int(os.environ.get("WEARWISE_DAILY_TRYON_LIMIT", "40")))

    # Tagging requests per user per UTC day.
    daily_tag_limit: int = field(default_factory=lambda: int(os.environ.get("WEARWISE_DAILY_TAG_LIMIT", "150")))

    # Browser origins allowed to call the API (the web app). Empty = none.
    cors_origins: list[str] = field(default_factory=lambda: _list("WEARWISE_CORS_ORIGINS"))

    # Local development only: accept requests without a sign-in token.
    allow_anonymous: bool = field(default_factory=lambda: os.environ.get("WEARWISE_DEV_ALLOW_ANONYMOUS") == "1")
