# Wearwise server (Cloudflare Worker)

One Cloudflare Worker serves the web app and the small API it needs, on the same address. It runs on Cloudflare's **free plan**.

| Path | What it does |
|---|---|
| `/` and every app page | The Flutter web app (static files from `../app/build/web`; no Worker cost) |
| `GET /health` | Liveness check |
| `POST /v1/tag-item` | Photos of one item → suggested tags (OpenAI by default, or Claude) |
| `POST /v1/try-on` | Your photos + an outfit → a picture of you wearing it (OpenAI image model), multipart upload |
| `POST /v1/auth/google/exchange`, `/refresh`, `/signout` | Keeps Google signed in on the web (browsers only get one-hour Google tokens) |

- Every API call needs the user's Google or Microsoft access token; the Worker checks it with Google or Microsoft.
- Photos pass through to the AI service and are never stored. The app has already turned them upright, removed EXIF/GPS and shrunk them to 1600 px.
- Each user gets a small Durable Object (SQLite) holding today's usage counts and, for Google on the web, their refresh token encrypted with `SESSION_KEY`.
- Daily limits per user: 150 tagged items, 10 Show on me pictures (`DAILY_TAG_LIMIT`, `DAILY_TRYON_LIMIT` in `wrangler.jsonc`). A failed request isn't counted.

## Run locally

```bash
cd worker && npm install
```

```bash
cd app && flutter build web --release --no-web-resources-cdn
```

Create `worker/.dev.vars` (not committed):

```
OPENAI_API_KEY=sk-...
DEV_ALLOW_ANONYMOUS=1
SESSION_KEY=any-32-or-more-random-characters-here
```

```bash
cd worker && npx wrangler dev
```

Open http://localhost:8787. `DEV_ALLOW_ANONYMOUS=1` lets you test as a guest; never set it in production.

To run the app with hot reload instead (`flutter run -d chrome --web-port 5000 --dart-define=WEARWISE_API_URL=http://localhost:8787`), add `CORS_ORIGINS=http://localhost:5000` to `.dev.vars`.

## Tests

```bash
cd worker && npm run typecheck && npm test
```

The tests start `wrangler dev` with a fake OpenAI and check every endpoint, input checks, daily limits and refunds.

## Deploy

**Automatic (GitHub Actions):** `.github/workflows/deploy.yml` tests, builds and deploys on every push that changes `app/` or `worker/`, and can be run by hand from the Actions tab. It needs the repository secret `CLOUDFLARE_API_TOKEN`; optional secrets `OPENAI_API_KEY` and `GOOGLE_CLIENT_SECRET` and variables `GOOGLE_WEB_CLIENT_ID` and `MS_CLIENT_ID` are listed at the top of the workflow. It makes `SESSION_KEY` itself on the first deploy.

**By hand:**

1. Build the web app (see above), with your sign-in client IDs:

   ```bash
   cd app && flutter build web --release --no-web-resources-cdn \
     --dart-define=GOOGLE_WEB_CLIENT_ID=xxx.apps.googleusercontent.com \
     --dart-define=MS_CLIENT_ID=00000000-0000-0000-0000-000000000000
   ```

2. Put your Google client IDs in `wrangler.jsonc`: `GOOGLE_WEB_CLIENT_ID` (web) and `GOOGLE_CLIENT_IDS` (web, Android and iOS, comma-separated).
3. Sign in to Cloudflare and add the secrets:

   ```bash
   cd worker && npx wrangler login
   ```

   ```bash
   npx wrangler secret put OPENAI_API_KEY
   ```

   ```bash
   npx wrangler secret put SESSION_KEY
   ```

   ```bash
   npx wrangler secret put GOOGLE_CLIENT_SECRET
   ```

   `SESSION_KEY`: 32 or more random characters, e.g. from `openssl rand -base64 32`. Changing it signs everyone out of Google on the web. `GOOGLE_CLIENT_SECRET` is the secret of the Google **web** OAuth client. Optional: `ANTHROPIC_API_KEY` with `AI_PROVIDER` set to `anthropic`.

4. Deploy:

   ```bash
   npx wrangler deploy
   ```

   The site is at `https://wearwise.<your-subdomain>.workers.dev`. Add that address to the Google web client's *Authorised JavaScript origins* and `https://.../auth.html` to the Microsoft app's SPA redirect URIs.

Phone apps don't use the same address automatically: build them with `--dart-define=WEARWISE_API_URL=https://wearwise.<your-subdomain>.workers.dev`.

## Costs

- Cloudflare free plan: 100,000 requests a day, 10 ms CPU per request (waiting for OpenAI doesn't count). Static files are free.
- OpenAI: charged per request; Show on me pictures cost much more than tagging. Set a monthly budget in the OpenAI dashboard.
