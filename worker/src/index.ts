// Wearwise on Cloudflare: the web app (static assets) and its API on one origin.
//
// GET  /health                    liveness check
// POST /v1/tag-item               photos of one item -> suggested tags
// POST /v1/try-on                 your photos + an outfit -> a picture of you wearing it (multipart)
// POST /v1/auth/google/exchange   web sign-in code -> access token + session
// POST /v1/auth/google/refresh    session -> fresh access token
// POST /v1/auth/google/signout    forget the session
//
// Photos are passed to the AI service and never stored.

import { type Env, int, list } from "./env";
import { ApiError, UpstreamError } from "./errors";
import { currentUser } from "./auth";
import { today, userState } from "./limits";
import { checkBase64Photo } from "./photos";
import { normalise } from "./schema";
import { makeTagger } from "./tagging";
import { readTryOn, render } from "./tryon";
import * as google from "./google";

export { UserState } from "./limits";

const MAX_JSON_BYTES = 25 * 1024 * 1024;
const MAX_FORM_BYTES = 40 * 1024 * 1024;

const json = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store" },
  });

async function readJson<T>(req: Request): Promise<T> {
  if (Number(req.headers.get("Content-Length") ?? 0) > MAX_JSON_BYTES) throw new ApiError(413, "The photos are too large.");
  try {
    return (await req.json()) as T;
  } catch {
    throw new ApiError(400, "The request isn't valid JSON.");
  }
}

async function tagItem(req: Request, env: Env): Promise<Response> {
  const user = await currentUser(req, env);
  const body = await readJson<{ photos?: unknown }>(req);
  if (!Array.isArray(body.photos) || body.photos.length < 1 || body.photos.length > 5) {
    throw new ApiError(400, "Send 1 to 5 photos.");
  }
  const photos = body.photos.map(checkBase64Photo);
  const day = today();
  const state = userState(env, user.id);
  if (!(await state.take("tag", day, int(env.DAILY_TAG_LIMIT, 150)))) {
    throw new ApiError(429, "You've reached today's photo-tagging limit. Try again tomorrow.");
  }
  const tagger = makeTagger(env);
  try {
    const raw = await tagger.tag(photos, AbortSignal.timeout(90_000));
    return json({ tags: normalise(raw), provider: tagger.name, model: tagger.model });
  } catch (e) {
    await state.refund("tag", day);
    console.warn("tagging failed:", String(e));
    throw new ApiError(502, "Couldn't tag these photos right now. Fill in the details yourself or try again.");
  }
}

async function tryOn(req: Request, env: Env): Promise<Response> {
  const user = await currentUser(req, env);
  if (Number(req.headers.get("Content-Length") ?? 0) > MAX_FORM_BYTES) throw new ApiError(413, "The photos are too large.");
  let form: FormData;
  try {
    form = await req.formData();
  } catch {
    throw new ApiError(400, "The request is incomplete.");
  }
  const input = await readTryOn(form);
  const day = today();
  const state = userState(env, user.id);
  if (!(await state.take("tryon", day, int(env.DAILY_TRYON_LIMIT, 10)))) {
    throw new ApiError(429, "You've made today's limit of pictures. Try again tomorrow.");
  }
  try {
    const image = await render(env, input, user.id, AbortSignal.timeout(170_000));
    return json({ image, model: env.TRYON_MODEL ?? "gpt-image-2" });
  } catch (e) {
    await state.refund("tryon", day);
    if (e instanceof DOMException && e.name === "TimeoutError") throw new ApiError(504, "The picture took too long. Try again.");
    console.warn("try-on failed:", String(e));
    throw new ApiError(502, (e instanceof UpstreamError && e.userMessage) || "Couldn't make the picture right now. Try again.");
  }
}

async function route(req: Request, env: Env): Promise<Response> {
  const { pathname } = new URL(req.url);
  if (pathname === "/health") return json({ status: "ok" });
  if (req.method !== "POST") throw new ApiError(405, "Use POST.");
  switch (pathname) {
    case "/v1/tag-item":
      return tagItem(req, env);
    case "/v1/try-on":
      return tryOn(req, env);
    case "/v1/auth/google/exchange":
      return json(await google.exchange(env, await readJson(req)));
    case "/v1/auth/google/refresh":
      return json(await google.refresh(env, await readJson(req)));
    case "/v1/auth/google/signout":
      return json(await google.signOut(env, await readJson(req)));
    default:
      throw new ApiError(404, "Not found.");
  }
}

/** Only for local development, when the app is served from another origin. */
function cors(req: Request, env: Env, res: Response): Response {
  const origin = req.headers.get("Origin");
  if (!origin || !list(env.CORS_ORIGINS).includes(origin)) return res;
  const out = new Response(res.body, res);
  out.headers.set("Access-Control-Allow-Origin", origin);
  out.headers.set("Access-Control-Allow-Methods", "GET, POST");
  out.headers.set("Access-Control-Allow-Headers", "Authorization, Content-Type, X-Wearwise-Provider");
  out.headers.set("Access-Control-Max-Age", "600");
  out.headers.append("Vary", "Origin");
  return out;
}

export default {
  async fetch(req, env): Promise<Response> {
    const { pathname } = new URL(req.url);
    if (pathname !== "/health" && !pathname.startsWith("/v1/")) return env.ASSETS.fetch(req);
    if (req.method === "OPTIONS") return cors(req, env, new Response(null, { status: 204 }));
    let res: Response;
    try {
      res = await route(req, env);
    } catch (e) {
      if (e instanceof ApiError) res = json({ detail: e.message }, e.status);
      else {
        console.error("unexpected error:", e instanceof Error ? e.stack : String(e));
        res = json({ detail: "Something went wrong. Try again." }, 500);
      }
    }
    return cors(req, env, res);
  },
} satisfies ExportedHandler<Env>;
