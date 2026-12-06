// The app shrinks photos and strips their metadata before upload, so the server
// only checks them. That keeps each request well inside the free plan's 10 ms of CPU.

import { ApiError } from "./errors";

export const MAX_PHOTO_BYTES = 4 * 1024 * 1024;

export type ImageType = "image/jpeg" | "image/png" | "image/webp";

/** Media type from the first bytes of a base64 photo. */
export function typeOfBase64(b64: string): ImageType | null {
  if (b64.startsWith("/9j/")) return "image/jpeg";
  if (b64.startsWith("iVBOR")) return "image/png";
  if (b64.startsWith("UklGR")) return "image/webp";
  return null;
}

/** Checks one base64 photo and returns its media type. */
export function checkBase64Photo(b64: unknown): { data: string; type: ImageType } {
  if (typeof b64 !== "string" || b64.length < 100) throw new ApiError(400, "A photo is missing or empty.");
  const data = b64.startsWith("data:") ? b64.slice(b64.indexOf(",") + 1) : b64;
  if (data.length > Math.ceil((MAX_PHOTO_BYTES * 4) / 3) + 4) throw new ApiError(400, "A photo is larger than 4 MB.");
  const type = typeOfBase64(data);
  if (!type) throw new ApiError(400, "A photo isn't a JPEG, PNG or WebP image.");
  return { data, type };
}

/** Checks an uploaded photo file. */
export async function checkFilePhoto(f: unknown, what: string): Promise<File> {
  if (!(f instanceof File)) throw new ApiError(400, `${what} is missing.`);
  if (f.size === 0) throw new ApiError(400, `${what} is empty.`);
  if (f.size > MAX_PHOTO_BYTES) throw new ApiError(400, `${what} is larger than 4 MB.`);
  const head = new Uint8Array(await f.slice(0, 12).arrayBuffer());
  const jpeg = head[0] === 0xff && head[1] === 0xd8;
  const png = head[0] === 0x89 && head[1] === 0x50;
  const webp = head[8] === 0x57 && head[9] === 0x45 && head[10] === 0x42 && head[11] === 0x50;
  if (!jpeg && !png && !webp) throw new ApiError(400, `${what} isn't a JPEG, PNG or WebP image.`);
  const type = jpeg ? "image/jpeg" : png ? "image/png" : "image/webp";
  return f.type === type ? f : new File([f], f.name || "photo", { type });
}
