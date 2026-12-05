"""Pick the tagging provider from settings."""

from __future__ import annotations

from ..settings import Settings
from .base import TaggingError, TaggingProvider


def make_provider(settings: Settings) -> TaggingProvider:
    if settings.ai_provider == "anthropic":
        from .anthropic_provider import AnthropicTagger

        return AnthropicTagger(settings.anthropic_model, effort=settings.anthropic_effort)
    if settings.ai_provider == "openai":
        from .openai_provider import OpenAITagger

        return OpenAITagger(settings.openai_model)
    raise ValueError(f"Unknown WEARWISE_AI_PROVIDER {settings.ai_provider!r} (use 'openai' or 'anthropic').")


__all__ = ["TaggingError", "TaggingProvider", "make_provider"]
