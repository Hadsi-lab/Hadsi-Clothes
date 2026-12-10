import type { UserState } from "./limits";

export interface Env {
  ASSETS: Fetcher;
  USER_STATE: DurableObjectNamespace<UserState>;

  AI_PROVIDER?: string; // "openai" (default) or "anthropic"
  OPENAI_MODEL?: string;
  ANTHROPIC_MODEL?: string;
  ANTHROPIC_EFFORT?: string;
  TRYON_MODEL?: string;
  TRYON_QUALITY?: string;
  TRYON_DRAFT_QUALITY?: string;
  DAILY_DRAFT_LIMIT?: string;
  DAILY_IMPORT_LIMIT?: string;
  DAILY_TAG_LIMIT?: string;
  DAILY_TRYON_LIMIT?: string;
  /** Comma-separated OAuth client IDs whose Google tokens are accepted. Empty = any. */
  GOOGLE_CLIENT_IDS?: string;
  /** The web client ID used for the stay-signed-in code exchange. */
  GOOGLE_WEB_CLIENT_ID?: string;
  /** Local development only: "1" accepts requests without a sign-in. */
  DEV_ALLOW_ANONYMOUS?: string;
  /** Local development only: browser origins allowed to call the API from elsewhere. */
  CORS_ORIGINS?: string;
  /** Override for tests: where OpenAI calls go. */
  OPENAI_BASE_URL?: string;

  OPENAI_API_KEY?: string;
  ANTHROPIC_API_KEY?: string;
  GOOGLE_CLIENT_SECRET?: string;
  /** Random secret (32+ characters) that seals sign-in sessions and stored tokens. */
  SESSION_KEY?: string;
}

export const list = (v?: string) => (v ?? "").split(",").map((s) => s.trim()).filter(Boolean);
export const int = (v: string | undefined, fallback: number) => {
  const n = Number.parseInt(v ?? "", 10);
  return Number.isFinite(n) ? n : fallback;
};
