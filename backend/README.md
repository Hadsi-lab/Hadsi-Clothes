# Wearwise API

Small server for the AI features the app can't run on the device. Right now that's **photo tagging**: photos of one item in, suggested details out.

The model key stays on the server. Photos are handled in memory and never stored. Metadata such as GPS location is removed before a photo reaches the model.

## Endpoints

| | |
|---|---|
| `POST /v1/tag-item` | Body `{"photos": ["<base64>", ...]}` (1–5 photos, JPEG/PNG/WebP, up to 6 MB each). Returns `{"tags": {...}, "provider", "model"}`. |
| `POST /v1/try-on` | Body `{"person_photos": [...1–4], "pieces": [{"slot", "description", "colour", "photo"?}...1–7], "pose", "scene", "angle", "reference"?, "height_cm"?, "consent": true}`. Returns `{"image": "<base64 JPEG 1024×1536>", "model"}`. Poses: standing, walking, sitting, leaning. Scenes: studio, street, cafe, park, beach, evening, office. Angles: front, three_quarter, side, back. `reference` is the front picture, so other angles match it. |
| `GET /health` | `{"status": "ok"}` |

Requests need `Authorization: Bearer <access token>` and `X-Wearwise-Provider: google` or `microsoft`. This is the token the app already holds for the user's Drive or OneDrive. The server checks it with Google (tokeninfo) or Microsoft (Graph `/me`) and caches the result for up to 10 minutes.

Tags: `is_clothing`, `name`, `category`, `colours`, `pattern`, `formality` (1–5), `warmth` (1–5), `waterproof`, `activewear`, `seasons` (empty means all year), `brand`, `size`, `material` (these three only when a label is readable), and `confidence`. The values match `app/lib/models/catalog.dart`.

Errors: 401 not signed in, 429 daily limit, 400 unreadable photo, 502 model failed, 504 timed out. Each comes with a `detail` message the app shows as is.

## Run locally

```bash
cd backend
python3 -m venv .venv
.venv/bin/pip install -e '.[dev]'
.venv/bin/pytest
OPENAI_API_KEY=sk-... WEARWISE_DEV_ALLOW_ANONYMOUS=1 WEARWISE_CORS_ORIGINS=http://localhost:5000 \
  .venv/bin/uvicorn --factory wearwise_api.main:create_app --port 8787
```

Then run the app with `--dart-define=WEARWISE_API_URL=http://localhost:8787`. Dev mode accepts requests without a sign-in, so you can test as a guest.

## Settings (environment variables)

| Variable | Default | |
|---|---|---|
| `WEARWISE_AI_PROVIDER` | `openai` | `openai` or `anthropic` |
| `OPENAI_API_KEY` | | Needed for `openai` |
| `WEARWISE_OPENAI_MODEL` | `gpt-5.4-mini` | |
| `ANTHROPIC_API_KEY` | | Needed for `anthropic` |
| `WEARWISE_ANTHROPIC_MODEL` | `claude-opus-5-5` | |
| `WEARWISE_ANTHROPIC_EFFORT` | `low` | `low`, `medium`, `high` |
| `WEARWISE_GOOGLE_CLIENT_IDS` | | Comma-separated Google client IDs (web, iOS, Android). Tokens issued to other apps are refused. **Set this in production.** |
| `WEARWISE_CORS_ORIGINS` | | Comma-separated web-app origins, e.g. `https://app.wearwise.au` |
| `WEARWISE_DAILY_TAG_LIMIT` | `150` | Tagging requests per user per UTC day |
| `WEARWISE_TRYON_MODEL` | `gpt-image-2` | Image model for Show on me (OpenAI only: Claude doesn't make images) |
| `WEARWISE_TRYON_QUALITY` | `medium` | `low`, `medium` or `high`. Higher looks better, costs more and is slower |
| `WEARWISE_DAILY_TRYON_LIMIT` | `40` | Pictures per user per UTC day |
| `WEARWISE_DEV_ALLOW_ANONYMOUS` | | `1` accepts requests with no token. **Local use only.** |

## Deploy

```bash
docker build -t wearwise-api backend
docker run -p 8080:8080 -e OPENAI_API_KEY=... -e WEARWISE_GOOGLE_CLIENT_IDS=... -e WEARWISE_CORS_ORIGINS=... wearwise-api
```

Any container host works, such as Cloud Run or Azure Container Apps. Run one instance: the daily limit and token cache are kept in memory.

## Tested

- Unit tests: tag clean-up, photo handling (resize, metadata stripped, bad input), sign-in checks with stubbed Google/Microsoft, the cache, the daily limit, CORS, and request shapes for both providers.
- Live against OpenAI `gpt-5.4-mini`, about 2–3 s per item. A shirt photo with a visible label came back as "Navy short sleeve shirt", top, navy, casual, brand and size read from the label. Boots came back as "Tan suede Chelsea boots", shoes.
- Try-on, live with `gpt-image-2` on an AI-generated test person: about 25 s per picture. Face, build and clothes stayed the same across the front, side and back views and across scenes.
- Claude: request shape is unit-tested only. No Anthropic key was available here to test it live.

## Code

```
wearwise_api/
  main.py        FastAPI app (create_app)
  auth.py        token checks with Google/Microsoft, daily limit
  images.py      decode, check, rotate, shrink, strip metadata
  tryon.py       Show on me: prompt, poses, scenes, angles, OpenAI image call
  schema.py      tag vocabulary, JSON schema for the model, clean-up
  prompts.py     tagging instructions
  settings.py    environment variables
  providers/     openai_provider.py, anthropic_provider.py
tests/
```
