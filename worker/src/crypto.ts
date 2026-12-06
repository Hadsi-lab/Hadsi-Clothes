// Sealing small JSON values with AES-GCM under SESSION_KEY: sign-in sessions
// handed to the browser and refresh tokens kept in storage.

import { ApiError } from "./errors";

const keys = new Map<string, Promise<CryptoKey>>();

function key(secret: string | undefined): Promise<CryptoKey> {
  if (!secret || secret.length < 32) throw new ApiError(503, "Staying signed in isn't set up on this server.");
  let k = keys.get(secret);
  if (!k) {
    k = crypto.subtle
      .digest("SHA-256", new TextEncoder().encode(secret))
      .then((raw) => crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["encrypt", "decrypt"]));
    keys.set(secret, k);
  }
  return k;
}

const b64url = (bytes: Uint8Array) =>
  btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
const unb64url = (s: string) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/")), (c) => c.charCodeAt(0));

/** Encrypts [value]; [purpose] binds it to one use so a token can't stand in for a session. */
export async function seal(secret: string | undefined, purpose: string, value: unknown): Promise<string> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const data = new TextEncoder().encode(JSON.stringify(value));
  const ct = new Uint8Array(
    await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: new TextEncoder().encode(purpose) }, await key(secret), data),
  );
  const out = new Uint8Array(iv.length + ct.length);
  out.set(iv);
  out.set(ct, iv.length);
  return b64url(out);
}

/** Decrypts a value from [seal], or returns null if it's damaged or was sealed for something else. */
export async function unseal<T>(secret: string | undefined, purpose: string, sealed: unknown): Promise<T | null> {
  const k = await key(secret);
  if (typeof sealed !== "string" || sealed.length < 24 || sealed.length > 4096) return null;
  try {
    const bytes = unb64url(sealed);
    const plain = await crypto.subtle.decrypt(
      { name: "AES-GCM", iv: bytes.slice(0, 12), additionalData: new TextEncoder().encode(purpose) }, k, bytes.slice(12),
    );
    return JSON.parse(new TextDecoder().decode(plain)) as T;
  } catch {
    return null;
  }
}

export async function sha256Hex(s: string): Promise<string> {
  const d = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)));
  return [...d].map((b) => b.toString(16).padStart(2, "0")).join("");
}
