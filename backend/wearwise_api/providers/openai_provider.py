"""Item tagging with OpenAI (Responses API, strict JSON schema output)."""

from __future__ import annotations

import base64
import json
from typing import Any

import openai

from ..prompts import TAGGING_INSTRUCTIONS
from ..schema import TAGS_SCHEMA
from .base import TaggingError


class OpenAITagger:
    name = "openai"

    def __init__(self, model: str, client: openai.AsyncOpenAI | None = None):
        self.model = model
        self._client = client or openai.AsyncOpenAI()

    async def tag(self, photos_jpeg: list[bytes]) -> dict[str, Any]:
        content: list[dict[str, Any]] = [
            {
                "type": "input_image",
                "image_url": "data:image/jpeg;base64," + base64.b64encode(p).decode("ascii"),
                "detail": "high",
            }
            for p in photos_jpeg
        ]
        content.append({"type": "input_text", "text": f"{len(photos_jpeg)} photo(s) of one item. Tag it."})
        try:
            response = await self._client.responses.create(
                model=self.model,
                instructions=TAGGING_INSTRUCTIONS,
                input=[{"role": "user", "content": content}],
                text={"format": {"type": "json_schema", "name": "item_tags", "schema": TAGS_SCHEMA, "strict": True}},
                max_output_tokens=4000,
            )
        except openai.APIError as e:
            raise TaggingError(f"OpenAI request failed: {e}") from e
        text = response.output_text
        if not text:
            raise TaggingError("OpenAI returned no tags (possibly refused or truncated).")
        try:
            return json.loads(text)
        except json.JSONDecodeError as e:
            raise TaggingError("OpenAI returned malformed tags.") from e
