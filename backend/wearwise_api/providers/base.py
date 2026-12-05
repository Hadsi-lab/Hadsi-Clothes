from __future__ import annotations

from typing import Any, Protocol


class TaggingError(Exception):
    """The model couldn't produce tags (refusal, bad output, provider outage)."""


class TaggingProvider(Protocol):
    name: str
    model: str

    async def tag(self, photos_jpeg: list[bytes]) -> dict[str, Any]:
        """Return the raw tag object matching schema.TAGS_SCHEMA."""
        ...
