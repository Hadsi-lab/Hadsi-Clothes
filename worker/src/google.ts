// Staying signed in with Google on the web. Browsers only get one-hour Google
// tokens, so the app sends a one-time code here; we swap it for a refresh token,
// keep that encrypted in the user's Durable Object, and hand the app a sealed
// session it can trade for fresh access tokens. Mobile apps don't need this.

import { type Env } from "./env";
import { ApiError } from "./errors";
import { seal, unseal } from "./crypto";
import { userState } from "./limits";

const TOKEN_URL = "https://oauth2.googleapis.com/token";
const SESSION = "google-session";
const REFRESH = "google-refresh";
const SESSION_DAYS = 180;

interface TokenResponse {
  access_token?: string;
  expires_in?: number;
  refresh_token?: string;
  scope?: string;
  error?: string;
  error_description?: string;
}

interface Session {
  sub: string;
  exp: number; // ms since epoch
}

function config(env: Env) {
  if (!env.GOOGLE_WEB_CLIENT_ID || !env.GOOGLE_CLIENT_SECRET) {
    throw new ApiError(503, "Staying signed in with Google isn't set up on this server.");
  }
  return { client_id: env.GOOGLE_WEB_CLIENT_ID, client_secret: env.GOOGLE_CLIENT_SECRET };
}

async function token(env: Env, params: Record<string, string>): Promise<TokenResponse> {
  const res = await fetch(TOKEN_URL, { method: "POST", body: new URLSearchParams({ ...config(env), ...params }) });
  const body = (await res.json().catch(() => ({}))) as TokenResponse;
  if (!res.ok && !body.error) body.error = `http_${res.status}`;
  return body;
}

const newSession = (env: Env, sub: string) =>
  seal(env.SESSION_KEY, SESSION, { sub, exp: Date.now() + SESSION_DAYS * 86_400_000 } satisfies Session);

async function session(env: Env, value: unknown): Promise<Session> {
  const s = await unseal<Session>(env.SESSION_KEY, SESSION, value);
  if (!s?.sub || s.exp < Date.now()) throw new ApiError(401, "Sign in with Google again.");
  return s;
}

/** POST {code}: the one-time code from Google's sign-in popup. */
export async function exchange(env: Env, body: { code?: unknown }) {
  if (typeof body.code !== "string" || body.code.length < 10 || body.code.length > 2048) {
    throw new ApiError(400, "The Google sign-in code is missing.");
  }
  const t = await token(env, { code: body.code, grant_type: "authorization_code", redirect_uri: "postmessage" });
  if (t.error || !t.access_token) {
    console.warn("google code exchange failed", t.error, t.error_description);
    throw new ApiError(401, "Google sign-in didn't complete. Try again.");
  }
  const who = await fetch("https://openidconnect.googleapis.com/v1/userinfo", {
    headers: { Authorization: `Bearer ${t.access_token}` },
  });
  if (!who.ok) throw new ApiError(502, "Google didn't confirm the account.");
  const me = (await who.json()) as { sub?: string; email?: string; name?: string };
  if (!me.sub) throw new ApiError(502, "Google didn't confirm the account.");

  const state = userState(env, `google:${me.sub}`);
  // Google sends a refresh token only the first time someone agrees; keep the one we have otherwise.
  if (t.refresh_token) await state.putSecret(REFRESH, await seal(env.SESSION_KEY, REFRESH, t.refresh_token));
  const persistent = t.refresh_token != null || (await state.getSecret(REFRESH)) != null;
  return {
    access_token: t.access_token,
    expires_in: t.expires_in ?? 3600,
    scope: t.scope ?? "",
    email: me.email ?? null,
    name: me.name ?? null,
    session: persistent ? await newSession(env, me.sub) : null,
    persistent,
  };
}

/** POST {session}: a fresh access token, and the session renewed. */
export async function refresh(env: Env, body: { session?: unknown }) {
  const s = await session(env, body.session);
  const state = userState(env, `google:${s.sub}`);
  const stored = await unseal<string>(env.SESSION_KEY, REFRESH, await state.getSecret(REFRESH));
  if (!stored) throw new ApiError(401, "Sign in with Google again.");
  const t = await token(env, { refresh_token: stored, grant_type: "refresh_token" });
  if (t.error === "invalid_grant") {
    await state.deleteSecret(REFRESH); // revoked or expired at Google
    throw new ApiError(401, "Sign in with Google again.");
  }
  if (t.error || !t.access_token) {
    console.warn("google refresh failed", t.error, t.error_description);
    throw new ApiError(502, "Couldn't reach Google. Try again.");
  }
  return { access_token: t.access_token, expires_in: t.expires_in ?? 3600, scope: t.scope ?? "", session: await newSession(env, s.sub) };
}

/** POST {session}: forget and revoke the stored refresh token. */
export async function signOut(env: Env, body: { session?: unknown }) {
  const s = await unseal<Session>(env.SESSION_KEY, SESSION, body.session);
  if (!s?.sub) return { ok: true };
  const state = userState(env, `google:${s.sub}`);
  const stored = await unseal<string>(env.SESSION_KEY, REFRESH, await state.getSecret(REFRESH));
  await state.deleteSecret(REFRESH);
  if (stored) {
    await fetch("https://oauth2.googleapis.com/revoke", { method: "POST", body: new URLSearchParams({ token: stored }) })
      .catch(() => undefined);
  }
  return { ok: true };
}
