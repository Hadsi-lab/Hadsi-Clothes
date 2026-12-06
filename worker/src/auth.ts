// Checks that a request comes from someone signed in to Wearwise. The app sends
// the access token it holds for the user's Google Drive or OneDrive; we confirm
// it with Google or Microsoft and use their account ID as the user ID.

import { type Env, list } from "./env";
import { ApiError } from "./errors";
import { sha256Hex } from "./crypto";

export interface User {
  id: string;
  provider: "google" | "microsoft" | "dev";
}

const CACHE_MS = 10 * 60 * 1000;
const cache = new Map<string, { user: User; until: number }>();

export async function currentUser(req: Request, env: Env): Promise<User> {
  const auth = req.headers.get("Authorization");
  const provider = req.headers.get("X-Wearwise-Provider");
  if (!auth || !auth.toLowerCase().startsWith("bearer ")) {
    if (env.DEV_ALLOW_ANONYMOUS === "1") return { id: "anonymous", provider: "dev" };
    throw new ApiError(401, "Sign in with Google or Microsoft to use this.");
  }
  const token = auth.slice(7).trim();
  const key = await sha256Hex(`${provider}:${token}`);
  const hit = cache.get(key);
  if (hit && hit.until > Date.now()) return hit.user;

  let user: User, ttlSeconds: number;
  if (provider === "google") [user, ttlSeconds] = await google(token, env);
  else if (provider === "microsoft") [user, ttlSeconds] = await microsoft(token);
  else throw new ApiError(401, "Unknown sign-in provider.");

  if (cache.size > 5000) cache.clear();
  cache.set(key, { user, until: Date.now() + Math.min(ttlSeconds * 1000, CACHE_MS) });
  return user;
}

async function google(token: string, env: Env): Promise<[User, number]> {
  const res = await fetch(`https://oauth2.googleapis.com/tokeninfo?access_token=${encodeURIComponent(token)}`);
  if (res.status !== 200) throw new ApiError(401, "Your Google sign-in has expired. Reconnect and try again.");
  const info = (await res.json()) as { aud?: string; azp?: string; sub?: string; expires_in?: string };
  const allowed = list(env.GOOGLE_CLIENT_IDS);
  if (allowed.length && !allowed.includes(info.azp ?? "") && !allowed.includes(info.aud ?? "")) {
    throw new ApiError(401, "This Google sign-in wasn't issued to Wearwise.");
  }
  if (!info.sub) throw new ApiError(401, "Google didn't confirm the account.");
  return [{ id: `google:${info.sub}`, provider: "google" }, Number(info.expires_in ?? 300) || 300];
}

async function microsoft(token: string): Promise<[User, number]> {
  const res = await fetch("https://graph.microsoft.com/v1.0/me?$select=id", { headers: { Authorization: `Bearer ${token}` } });
  if (res.status !== 200) throw new ApiError(401, "Your Microsoft sign-in has expired. Reconnect and try again.");
  const id = ((await res.json()) as { id?: string }).id;
  if (!id) throw new ApiError(401, "Microsoft didn't confirm the account.");
  return [{ id: `microsoft:${id}`, provider: "microsoft" }, 300];
}
