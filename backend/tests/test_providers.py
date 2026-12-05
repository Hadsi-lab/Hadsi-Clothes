"""Provider adapters against stubbed SDK clients (no network)."""

import json
from types import SimpleNamespace

import pytest

from wearwise_api.providers import TaggingError
from wearwise_api.providers.anthropic_provider import AnthropicTagger
from wearwise_api.providers.openai_provider import OpenAITagger

from .test_api import GOOD


class Recorder:
    def __init__(self, result):
        self.result, self.kwargs = result, None

    async def create(self, **kwargs):
        self.kwargs = kwargs
        return self.result


async def test_openai_request_shape():
    rec = Recorder(SimpleNamespace(output_text=json.dumps(GOOD)))
    tagger = OpenAITagger("gpt-x", client=SimpleNamespace(responses=rec))
    assert await tagger.tag([b"\xff\xd8jpeg"]) == GOOD
    content = rec.kwargs["input"][0]["content"]
    assert content[0]["image_url"].startswith("data:image/jpeg;base64,")
    assert rec.kwargs["text"]["format"]["strict"] is True


async def test_anthropic_request_shape():
    msg = SimpleNamespace(stop_reason="end_turn", content=[SimpleNamespace(type="text", text=json.dumps(GOOD))])
    rec = Recorder(msg)
    tagger = AnthropicTagger("claude-x", client=SimpleNamespace(beta=SimpleNamespace(messages=rec)))
    assert await tagger.tag([b"\xff\xd8jpeg"]) == GOOD
    assert rec.kwargs["messages"][0]["content"][0]["source"]["media_type"] == "image/jpeg"
    assert rec.kwargs["output_config"]["format"]["type"] == "json_schema"


async def test_anthropic_refusal():
    msg = SimpleNamespace(stop_reason="refusal", content=[])
    tagger = AnthropicTagger("claude-x", client=SimpleNamespace(beta=SimpleNamespace(messages=Recorder(msg))))
    with pytest.raises(TaggingError):
        await tagger.tag([b"x"])
