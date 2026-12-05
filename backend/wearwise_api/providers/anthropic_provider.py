"""Item tagging with Claude (Messages API, structured JSON output)."""

from __future__ import annotations

import base64
import json
from typing import Any

import anthropic

from ..prompts import TAGGING_INSTRUCTIONS
from ..schema import TAGS_SCHEMA
from .base import TaggingError


class AnthropicTagger:
    name = "anthropic"

    def __init__(self, model: str, effort: str = "low", client: anthropic.AsyncAnthropic | None = None):
        self.model = model
        self.effort = effort
        self._client = client or anthropic.AsyncAnthropic()

    async def tag(self, photos_jpeg: list[bytes]) -> dict[str, Any]:
        content: list[dict[str, Any]] = [
            {
                "type": "image",
                "source": {
                    "type": "base64",
                    "media_type": "image/jpeg",
                    "data": base64.standard_b64encode(p).decode("ascii"),
                },
            }
            for p in photos_jpeg
        ]
        content.append({"type": "text", "text": f"{len(photos_jpeg)} photo(s) of one item. Tag it."})
        try:
            response = await self._client.beta.messages.create(
                model=self.model,
                max_tokens=16000,
                system=TAGGING_INSTRUCTIONS,
                messages=[{"role": "user", "content": content}],
                output_config={
                    "effort": self.effort,
                    "format": {"type": "json_schema", "schema": TAGS_SCHEMA},
                },
                # If the model declines on policy grounds, the API retries on its default fallback.
                betas=["server-side-fallback-2026-07-01"],
                fallbacks="default",
            )
        except anthropic.RateLimitError as e:
            raise TaggingError("Claude is busy (rate limited). Try again shortly.") from e
        except anthropic.APIStatusError as e:
            raise TaggingError(f"Claude request failed ({e.status_code}).") from e
        except anthropic.APIConnectionError as e:
            raise TaggingError("Couldn't reach Claude.") from e

        if response.stop_reason == "refusal":
            raise TaggingError("Claude declined to tag these photos.")
        if response.stop_reason == "max_tokens":
            raise TaggingError("Claude's answer was cut off.")
        text = next((b.text for b in response.content if b.type == "text"), None)
        if not text:
            raise TaggingError("Claude returned no tags.")
        try:
            return json.loads(text)
        except json.JSONDecodeError as e:
            raise TaggingError("Claude returned malformed tags.") from e
