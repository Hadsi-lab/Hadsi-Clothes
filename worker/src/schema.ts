// Tag vocabulary shared with the app (keep in step with app/lib/models/catalog.dart),
// the JSON schema the model must answer in, and clean-up of what comes back.

export const CATEGORIES = ["top", "bottom", "onePiece", "outerwear", "shoes", "bag", "accessory", "swimwear", "sleepwear"];
export const COLOURS = [
  "black", "white", "grey", "navy", "cream", "beige", "tan", "brown", "denim", "olive", "green",
  "blue", "light blue", "red", "burgundy", "pink", "purple", "yellow", "orange", "gold", "silver",
];
export const PATTERNS = ["plain", "striped", "checked", "floral", "printed", "textured"];
export const SEASONS = ["summer", "autumn", "winter", "spring"];
export const CONFIDENCE = ["low", "medium", "high"];

const nullableString = (description: string) => ({ anyOf: [{ type: "string" }, { type: "null" }], description });

/** Strict JSON schema; both OpenAI and Claude structured outputs accept this subset. */
export const TAGS_SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: [
    "is_clothing", "name", "category", "colours", "pattern", "formality", "warmth",
    "waterproof", "activewear", "seasons", "brand", "size", "material", "confidence",
  ],
  properties: {
    is_clothing: { type: "boolean", description: "False if the photos don't show a clothing item, shoes, bag or accessory." },
    name: { type: "string", description: "Short everyday name, colour first, 2-5 words, e.g. 'Navy linen shirt'." },
    category: { type: "string", enum: CATEGORIES },
    colours: { type: "array", items: { type: "string", enum: COLOURS }, description: "1-4 colours from the list, main colour first." },
    pattern: { type: "string", enum: PATTERNS },
    formality: {
      type: "integer", enum: [1, 2, 3, 4, 5],
      description: "1 very casual (gym, lounge), 2 casual, 3 smart casual, 4 smart (office, dinner), 5 formal (suit, gown).",
    },
    warmth: {
      type: "integer", enum: [1, 2, 3, 4, 5],
      description: "1 for hot days (singlet, shorts, sandals), 3 mild, 5 for cold weather (wool coat, boots).",
    },
    waterproof: { type: "boolean" },
    activewear: { type: "boolean", description: "Made for sport, running or the gym." },
    seasons: { type: "array", items: { type: "string", enum: SEASONS }, description: "Seasons it suits. Empty if it suits all year." },
    brand: nullableString("Brand, only if readable on a label or logo. Otherwise null."),
    size: nullableString("Size, only if readable on a label (e.g. 'M', '10', 'EU 42'). Otherwise null."),
    material: nullableString("Fabric, only if readable on a care label (e.g. '100% linen'). Otherwise null."),
    confidence: { type: "string", enum: CONFIDENCE },
  },
} as const;

export interface ItemTags {
  is_clothing: boolean;
  name: string;
  category: string;
  colours: string[];
  pattern: string;
  formality: number;
  warmth: number;
  waterproof: boolean;
  activewear: boolean;
  seasons: string[];
  brand: string | null;
  size: string | null;
  material: string | null;
  confidence: string;
}

const clamp = (v: unknown, fallback: number) => {
  const n = typeof v === "number" ? v : Number.parseInt(String(v), 10);
  return Number.isFinite(n) ? Math.max(1, Math.min(5, Math.trunc(n))) : fallback;
};

const cleanText = (v: unknown, limit: number): string | null => {
  if (typeof v !== "string") return null;
  const s = v.split(/\s+/).filter(Boolean).join(" ").slice(0, limit);
  return s || null;
};

/** Coerce a model answer into the app's vocabulary, whatever the provider returned. */
export function normalise(raw: Record<string, unknown>): ItemTags {
  const colours: string[] = [];
  for (const c of Array.isArray(raw.colours) ? raw.colours : []) {
    const name = String(c).toLowerCase().trim();
    if (COLOURS.includes(name) && !colours.includes(name)) colours.push(name);
  }
  let seasons = [...new Set((Array.isArray(raw.seasons) ? raw.seasons : []).map((s) => String(s).toLowerCase()))]
    .filter((s) => SEASONS.includes(s));
  if (seasons.length === SEASONS.length) seasons = []; // all year
  const pattern = String(raw.pattern ?? "plain").toLowerCase();
  const confidence = String(raw.confidence ?? "medium").toLowerCase();
  const category = String(raw.category);
  return {
    is_clothing: raw.is_clothing !== false,
    name: cleanText(raw.name, 60) ?? "New item",
    category: CATEGORIES.includes(category) ? category : "top",
    colours: colours.slice(0, 4),
    pattern: PATTERNS.includes(pattern) ? pattern : "plain",
    formality: clamp(raw.formality, 3),
    warmth: clamp(raw.warmth, 2),
    waterproof: raw.waterproof === true,
    activewear: raw.activewear === true,
    seasons,
    brand: cleanText(raw.brand, 40),
    size: cleanText(raw.size, 20),
    material: cleanText(raw.material, 80),
    confidence: CONFIDENCE.includes(confidence) ? confidence : "medium",
  };
}

export const TAGGING_INSTRUCTIONS = `You catalogue clothing for a personal wardrobe app. The photos all show ONE item the user owns: usually the front, maybe the back, a close-up of the fabric, the item being worn, or its care/brand label.

Describe that item using the schema.

- name: what a person would call it, colour first, 2-5 words ("Navy linen shirt", "White leather sneakers").
- category: top (shirts, tees, knits, blouses), bottom (trousers, jeans, shorts, skirts), onePiece (dresses, jumpsuits), outerwear (jackets, coats, blazers), shoes, bag, accessory (belts, hats, scarves, jewellery, watches, sunglasses, ties), swimwear, sleepwear.
- colours: pick the closest names from the list, main colour first. Denim-blue jeans are "denim". Judge colour under neutral light; ignore the background and any person wearing it.
- pattern: plain unless clearly striped, checked, floral, printed (graphics/logos/other prints) or textured (cable knit, bouclé, ribbing).
- formality and warmth: use the scales in the schema.
- waterproof: true only for rainwear or shoes/boots clearly made to be waterproof.
- seasons: leave empty if it suits all year in Australia; otherwise the seasons it suits.
- brand, size, material: only when you can actually read them on a label or logo. Never guess; use null.
- confidence: low if the photos are blurry, dark or show the item only partly.
- If the photos don't show clothing, shoes, a bag or an accessory, set is_clothing to false and fill the rest with your best placeholders.`;
