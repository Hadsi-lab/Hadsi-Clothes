// Pictures of the user wearing an outfit ("Show on me"). The user's photos and
// any piece photos pass straight through to the image model; nothing is stored.

import { type Env } from "./env";
import { ApiError, UpstreamError } from "./errors";
import { checkFilePhoto } from "./photos";
import { sha256Hex } from "./crypto";

export const POSES: Record<string, string> = {
  standing: "standing naturally, relaxed posture, arms at their sides or one hand in a pocket",
  walking: "walking mid-stride towards the camera, natural movement in the clothes",
  sitting: "sitting comfortably on a chair or bench, legs crossed or relaxed, whole outfit visible",
  leaning: "leaning casually against a wall, weight on one leg",
};
export const SCENES: Record<string, string> = {
  studio: "a plain seamless white studio background with soft even lighting and a gentle floor shadow",
  street: "a sunny city street with shopfronts, softly blurred background",
  cafe: "a bright cafe with timber tables and plants, softly blurred background",
  park: "a green park on a sunny afternoon, trees and grass, softly blurred background",
  beach: "a beach promenade with sand and sea behind, late afternoon light",
  evening: "an elegant evening venue with warm lights, softly blurred background",
  office: "a modern light-filled office, softly blurred background",
};
export const ANGLES: Record<string, string> = {
  front: "Camera faces the person straight on.",
  three_quarter: "Camera at a three-quarter angle, the person turned about 45 degrees to their left.",
  side: "Side profile: the person turned 90 degrees, seen fully from their side.",
  back: "Seen from behind: the person faces away from the camera, showing the back of the outfit and their hair.",
};

export interface Piece {
  slot: string;
  description: string;
  colour?: string | null;
  hasPhoto?: boolean;
}

export interface TryOnMeta {
  pieces: Piece[];
  pose: string;
  scene: string;
  angle: string;
  height_cm?: number | null;
  weight_kg?: number | null;
  body_shape?: string | null;
  /** "draft": quick, rougher picture. "full" (default): full quality. */
  quality?: string;
  /** The reference image is a draft of this same picture, to be remade at full quality. */
  refine?: boolean;
  consent: boolean;
}

export interface TryOnInput {
  meta: TryOnMeta;
  images: File[]; // person photos, then piece photos, then the reference
  personCount: number;
  pieceImage: number[]; // 1-based image number per piece, 0 when it has no photo
  hasReference: boolean;
}

const str = (v: unknown, max: number) => typeof v === "string" && v.trim().length > 0 && v.length <= max;

/** Reads and checks the multipart form the app sends. */
export async function readTryOn(form: FormData): Promise<TryOnInput> {
  let meta: TryOnMeta;
  try {
    meta = JSON.parse(String(form.get("meta") ?? "")) as TryOnMeta;
  } catch {
    throw new ApiError(400, "The request is incomplete.");
  }
  if (meta.consent !== true) throw new ApiError(400, "Agree to sending your photos before using Show on me.");
  meta.pose ??= "standing";
  meta.scene ??= "studio";
  meta.angle ??= "front";
  meta.quality ??= "full";
  if (meta.quality !== "draft" && meta.quality !== "full") throw new ApiError(400, "Unknown picture quality.");
  if (!(meta.pose in POSES) || !(meta.scene in SCENES) || !(meta.angle in ANGLES)) {
    throw new ApiError(400, "Unknown pose, scene or angle.");
  }
  if (meta.height_cm != null && (!Number.isInteger(meta.height_cm) || meta.height_cm < 90 || meta.height_cm > 230)) {
    throw new ApiError(400, "Height should be between 90 and 230 cm.");
  }
  if (meta.weight_kg != null && (!Number.isInteger(meta.weight_kg) || meta.weight_kg < 30 || meta.weight_kg > 250)) {
    throw new ApiError(400, "Weight should be between 30 and 250 kg.");
  }
  if (meta.body_shape != null && !(typeof meta.body_shape === "string" && meta.body_shape.length <= 80)) {
    throw new ApiError(400, "The body shape is too long.");
  }
  if (!Array.isArray(meta.pieces) || meta.pieces.length < 1 || meta.pieces.length > 7) {
    throw new ApiError(400, "An outfit needs 1 to 7 pieces.");
  }
  for (const p of meta.pieces) {
    if (!str(p.slot, 20) || !str(p.description, 120) || (p.colour != null && !(typeof p.colour === "string" && p.colour.length <= 30))) {
      throw new ApiError(400, "An outfit piece is missing its description.");
    }
  }
  if (meta.pieces.filter((p) => p.hasPhoto).length > 4) throw new ApiError(400, "Use photos for at most 4 pieces.");

  const person = form.getAll("person");
  if (person.length < 1 || person.length > 4) throw new ApiError(400, "Add 1 to 4 photos of yourself.");
  const images: File[] = [];
  for (const f of person) images.push(await checkFilePhoto(f, "A photo of you"));
  const personCount = images.length;
  const pieceImage: number[] = [];
  for (const [i, p] of meta.pieces.entries()) {
    if (p.hasPhoto) {
      images.push(await checkFilePhoto(form.get(`piece_${i}`), `The photo of your ${p.slot}`));
      pieceImage.push(images.length);
    } else {
      pieceImage.push(0);
    }
  }
  const ref = form.get("reference");
  if (ref != null) images.push(await checkFilePhoto(ref, "The earlier picture"));
  return { meta, images, personCount, pieceImage, hasReference: ref != null };
}

export function buildPrompt(input: TryOnInput): string {
  const { meta } = input;
  const lines = [
    "Create one photorealistic full-length fashion photo of the person shown in the reference photos, " +
      "wearing exactly the outfit described below.",
    "",
    `Images 1 to ${input.personCount} show the person. Keep their face, skin tone, hair, body shape and proportions ` +
      "exactly as in those photos. Do not slim, enlarge, age, beautify or otherwise change them.",
  ];
  if (meta.height_cm) lines.push(`They are about ${meta.height_cm} cm tall.`);
  if (meta.weight_kg) lines.push(`They weigh about ${meta.weight_kg} kg.`);
  if (meta.body_shape) lines.push(`They describe their body shape as ${meta.body_shape}.`);
  lines.push("", "Outfit (every piece below, and no other clothing or accessories):");
  meta.pieces.forEach((p, i) => {
    const colour = p.colour && !p.description.toLowerCase().includes(p.colour.toLowerCase()) ? ` (${p.colour})` : "";
    const photo = input.pieceImage[i] ? ` - match image ${input.pieceImage[i]} exactly (colour, fabric, pattern, details)` : "";
    lines.push(`- ${p.slot}: ${p.description}${colour}${photo}`);
  });
  if (input.hasReference && input.meta.refine) {
    lines.push(
      "",
      "The last image is a quick draft of this exact picture. Recreate it at full quality: the same person, clothes, " +
        "pose, camera angle, lighting and setting, with sharp, natural detail in the face, hair, hands and fabric.",
    );
  } else if (input.hasReference) {
    lines.push(
      "",
      "The last image is an earlier picture of this same person in this same outfit and scene. " +
        "Keep the person, the clothes, the lighting and the location identical to it; only the camera angle changes.",
    );
  }
  lines.push(
    "",
    `Pose: ${POSES[meta.pose]}.`,
    `Setting: ${SCENES[meta.scene]}.`,
    ANGLES[meta.angle]!,
    "Whole body in frame from head to shoes, natural fit and drape, realistic fabric texture, " +
      "professional fashion photography, no text, no logos added, no other people.",
  );
  return lines.join("\n");
}

/** Asks the image model for the picture; returns base64 JPEG. */
export async function render(env: Env, input: TryOnInput, userId: string, signal: AbortSignal): Promise<string> {
  const form = new FormData();
  form.set("model", env.TRYON_MODEL ?? "gpt-image-2");
  form.set("prompt", buildPrompt(input));
  for (const [i, f] of input.images.entries()) form.append("image[]", f, `ref-${i}.${f.type.split("/")[1] || "jpg"}`);
  form.set("size", "1024x1536");
  form.set("quality", input.meta.quality === "draft" ? (env.TRYON_DRAFT_QUALITY ?? "low") : (env.TRYON_QUALITY ?? "medium"));
  form.set("output_format", "jpeg");
  form.set("output_compression", "88");
  form.set("safety_identifier", (await sha256Hex(userId)).slice(0, 32)); // a hash, never the account ID

  const res = await fetch(`${env.OPENAI_BASE_URL ?? "https://api.openai.com/v1"}/images/edits`, {
    method: "POST",
    signal,
    headers: { Authorization: `Bearer ${env.OPENAI_API_KEY ?? ""}` },
    body: form,
  });
  if (!res.ok) {
    const text = (await res.text()).slice(0, 500);
    const declined = res.status === 400 && /safety|moderation/i.test(text);
    throw new UpstreamError(`Image request failed (${res.status}): ${text}`,
      declined ? "The image service declined these photos." : undefined);
  }
  const data = ((await res.json()) as { data?: { b64_json?: string }[] }).data?.[0]?.b64_json;
  if (!data) throw new UpstreamError("The image service returned no picture.");
  return data;
}
