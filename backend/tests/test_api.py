import base64

import httpx
import pytest
from fastapi.testclient import TestClient

from wearwise_api.auth import TokenVerifier
from wearwise_api.main import create_app
from wearwise_api.providers import TaggingError
from wearwise_api.settings import Settings

GOOD = {
    "is_clothing": True, "name": "Navy linen shirt", "category": "top", "colours": ["navy"],
    "pattern": "plain", "formality": 3, "warmth": 2, "waterproof": False, "activewear": False,
    "seasons": ["summer"], "brand": None, "size": None, "material": None, "confidence": "high",
}


class FakeTagger:
    name = "fake"
    model = "fake-1"

    def __init__(self, answer=GOOD, error=None):
        self.answer, self.error, self.calls = answer, error, []

    async def tag(self, photos):
        self.calls.append(photos)
        if self.error:
            raise self.error
        return self.answer


def google_ok(request: httpx.Request) -> httpx.Response:
    if request.url.host == "oauth2.googleapis.com":
        if request.url.params.get("access_token") == "good":
            return httpx.Response(200, json={"sub": "123", "azp": "web-id", "aud": "web-id", "expires_in": "3000"})
        return httpx.Response(400, json={"error": "invalid_token"})
    if request.url.host == "graph.microsoft.com":
        if request.headers["authorization"] == "Bearer ms-good":
            return httpx.Response(200, json={"id": "abc"})
        return httpx.Response(401)
    raise AssertionError(request.url)


def make(settings=None, tagger=None):
    settings = settings or Settings(google_client_ids=["web-id"], daily_tag_limit=3, allow_anonymous=False)
    seen = []

    def handler(request):
        seen.append(request)
        return google_ok(request)

    verifier = TokenVerifier(settings, httpx.AsyncClient(transport=httpx.MockTransport(handler)))
    tagger = tagger or FakeTagger()
    return TestClient(create_app(settings, tagger, verifier)), tagger, seen


GOOGLE = {"Authorization": "Bearer good", "X-Wearwise-Provider": "google"}


def test_health():
    client, _, _ = make()
    assert client.get("/health").json() == {"status": "ok"}


def test_tags_item_for_google_user(photo):
    client, tagger, _ = make()
    res = client.post("/v1/tag-item", json={"photos": [photo, photo]}, headers=GOOGLE)
    assert res.status_code == 200, res.text
    body = res.json()
    assert body["tags"]["name"] == "Navy linen shirt"
    assert body["provider"] == "fake"
    assert len(tagger.calls[0]) == 2
    assert all(p[:2] == b"\xff\xd8" for p in tagger.calls[0])  # re-encoded JPEG


def test_microsoft_user(photo):
    client, _, _ = make()
    res = client.post("/v1/tag-item", json={"photos": [photo]},
                      headers={"Authorization": "Bearer ms-good", "X-Wearwise-Provider": "microsoft"})
    assert res.status_code == 200


@pytest.mark.parametrize("headers", [
    {},
    {"Authorization": "Bearer bad", "X-Wearwise-Provider": "google"},
    {"Authorization": "Bearer good", "X-Wearwise-Provider": "yahoo"},
    {"Authorization": "Bearer ms-bad", "X-Wearwise-Provider": "microsoft"},
])
def test_rejects_unsigned_requests(photo, headers):
    client, tagger, _ = make()
    res = client.post("/v1/tag-item", json={"photos": [photo]}, headers=headers)
    assert res.status_code == 401
    assert res.json()["detail"]
    assert not tagger.calls


def test_rejects_google_token_for_another_app(photo):
    client, _, _ = make(Settings(google_client_ids=["other-app"], allow_anonymous=False))
    res = client.post("/v1/tag-item", json={"photos": [photo]}, headers=GOOGLE)
    assert res.status_code == 401


def test_token_check_is_cached(photo):
    client, _, seen = make()
    for _ in range(3):
        client.post("/v1/tag-item", json={"photos": [photo]}, headers=GOOGLE)
    assert len(seen) == 1


def test_daily_limit(photo):
    client, _, _ = make()
    codes = [client.post("/v1/tag-item", json={"photos": [photo]}, headers=GOOGLE).status_code for _ in range(4)]
    assert codes == [200, 200, 200, 429]


def test_anonymous_dev_mode(photo):
    client, _, _ = make(Settings(allow_anonymous=True))
    assert client.post("/v1/tag-item", json={"photos": [photo]}).status_code == 200


def test_bad_photo_is_400():
    client, tagger, _ = make()
    res = client.post("/v1/tag-item", json={"photos": ["nope"]}, headers=GOOGLE)
    assert res.status_code == 400 and not tagger.calls


def test_too_many_photos_is_422(photo):
    client, _, _ = make()
    assert client.post("/v1/tag-item", json={"photos": [photo] * 6}, headers=GOOGLE).status_code == 422


def test_provider_failure_is_502(photo):
    client, _, _ = make(tagger=FakeTagger(error=TaggingError("down")))
    res = client.post("/v1/tag-item", json={"photos": [photo]}, headers=GOOGLE)
    assert res.status_code == 502
    assert "down" not in res.json()["detail"]


def test_cors_for_web_app():
    client, _, _ = make(Settings(cors_origins=["https://app.wearwise.au"], allow_anonymous=False))
    res = client.options("/v1/tag-item", headers={
        "Origin": "https://app.wearwise.au", "Access-Control-Request-Method": "POST",
        "Access-Control-Request-Headers": "authorization,content-type,x-wearwise-provider",
    })
    assert res.headers["access-control-allow-origin"] == "https://app.wearwise.au"


# ---------------------------------------------------------------- try-on

class FakeRenderer:
    model = "fake-image"

    def __init__(self, error=None):
        self.calls, self.error = [], error

    async def render(self, images, prompt, user_id):
        self.calls.append((images, prompt, user_id))
        if self.error:
            raise self.error
        return b"\xff\xd8rendered"


def make_tryon(renderer=None, settings=None):
    settings = settings or Settings(google_client_ids=["web-id"], daily_tryon_limit=2, allow_anonymous=False)
    verifier = TokenVerifier(settings, httpx.AsyncClient(transport=httpx.MockTransport(google_ok)))
    renderer = renderer or FakeRenderer()
    return TestClient(create_app(settings, FakeTagger(), verifier, renderer)), renderer


def tryon_body(photo, **extra):
    return {
        "person_photos": [photo, photo],
        "pieces": [
            {"slot": "top", "description": "White linen shirt", "colour": "white"},
            {"slot": "bottom", "description": "My chinos", "colour": "tan", "photo": photo},
            {"slot": "shoes", "description": "Tan suede loafers"},
        ],
        "pose": "sitting",
        "scene": "cafe",
        "angle": "front",
        "consent": True,
        **extra,
    }


def test_try_on_renders_with_person_and_garment_refs(photo):
    client, renderer = make_tryon()
    res = client.post("/v1/try-on", json=tryon_body(photo, height_cm=178), headers=GOOGLE)
    assert res.status_code == 200, res.text
    assert base64.b64decode(res.json()["image"]) == b"\xff\xd8rendered"
    images, prompt, user_id = renderer.calls[0]
    assert len(images) == 3  # two of the person, one garment
    assert "Images 1 to 2 show the person" in prompt
    assert "match image 3 exactly" in prompt
    assert "White linen shirt\n" in prompt and "My chinos (tan)" in prompt
    assert "sitting" in prompt and "cafe" in prompt and "178 cm" in prompt
    assert user_id == "google:123"


def test_try_on_other_angle_uses_reference(photo):
    client, renderer = make_tryon()
    res = client.post("/v1/try-on", json=tryon_body(photo, angle="back", reference=photo), headers=GOOGLE)
    assert res.status_code == 200
    images, prompt, _ = renderer.calls[0]
    assert len(images) == 4
    assert "faces away from the camera" in prompt
    assert "only the camera angle changes" in prompt


def test_try_on_needs_consent_and_sign_in(photo):
    client, renderer = make_tryon()
    assert client.post("/v1/try-on", json=tryon_body(photo, consent=False), headers=GOOGLE).status_code == 400
    assert client.post("/v1/try-on", json=tryon_body(photo)).status_code == 401
    assert not renderer.calls


def test_try_on_daily_limit_and_validation(photo):
    client, _ = make_tryon()
    assert client.post("/v1/try-on", json=tryon_body(photo, scene="moon"), headers=GOOGLE).status_code == 422
    codes = [client.post("/v1/try-on", json=tryon_body(photo), headers=GOOGLE).status_code for _ in range(3)]
    assert codes == [200, 200, 429]


def test_try_on_failure_message(photo):
    client, _ = make_tryon(FakeRenderer(error=TaggingError("The image service declined these photos.")))
    res = client.post("/v1/try-on", json=tryon_body(photo), headers=GOOGLE)
    assert res.status_code == 502 and "declined" in res.json()["detail"]
