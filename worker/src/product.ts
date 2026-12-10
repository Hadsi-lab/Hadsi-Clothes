// Reading a product page (a shop link) so the user can add the colours and sizes
// they own to their wardrobe. Tries, in order: the Uniqlo product API, a Shopify
// store's product JSON, schema.org data in the page, then the AI model on the page text.

import { type Env } from "./env";
import { ApiError, UpstreamError } from "./errors";
import { CATEGORIES } from "./schema";

export interface ProductColour {
  name: string;
  image: string | null;
}

export interface Product {
  url: string;
  name: string;
  brand: string | null;
  category: string | null;
  colours: ProductColour[];
  sizes: string[];
  images: string[];
  source: string; // how it was read, for debugging
}

const MAX_HTML = 2 * 1024 * 1024;
const MAX_IMAGE = 8 * 1024 * 1024;
const HEADERS = { Accept: "text/html,application/xhtml+xml,application/json;q=0.9,*/*;q=0.8", "Accept-Language": "en-AU,en;q=0.9" };

/** Checks a link the user pasted: https, a real host name. */
export function checkUrl(raw: unknown): URL {
  if (typeof raw !== "string" || raw.length > 2000) throw new ApiError(400, "Paste a link to the product page.");
  let url: URL;
  try {
    url = new URL(raw.trim());
  } catch {
    throw new ApiError(400, "That isn't a valid link.");
  }
  if (url.protocol === "http:") url.protocol = "https:";
  const host = url.hostname;
  if (url.protocol !== "https:" || !host.includes(".") || /^[\d.]+$/.test(host) || host.includes(":") ||
    host === "localhost" || host.endsWith(".local") || host.endsWith(".internal")) {
    throw new ApiError(400, "Use a link to a shop's web page (https://…).");
  }
  return url;
}

const clean = (s: unknown, max = 120): string | null => {
  if (typeof s !== "string") return null;
  const t = decodeEntities(s).replace(/\s+/g, " ").trim();
  return t ? t.slice(0, max) : null;
};

function decodeEntities(s: string): string {
  return s
    .replace(/&#(\d+);/g, (_, n) => String.fromCodePoint(Number(n)))
    .replace(/&#x([0-9a-f]+);/gi, (_, n) => String.fromCodePoint(parseInt(n, 16)))
    .replace(/&quot;/g, '"').replace(/&#39;|&apos;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">")
    .replace(/&nbsp;/g, " ").replace(/&amp;/g, "&");
}

const abs = (u: unknown, base: URL): string | null => {
  if (typeof u !== "string" || !u.trim()) return null;
  try {
    const out = new URL(u.trim().startsWith("//") ? `https:${u.trim()}` : u.trim(), base);
    return out.protocol === "https:" || out.protocol === "http:" ? out.toString() : null;
  } catch {
    return null;
  }
};

/** Title case for shouty names such as "09 BLACK" → "Black". */
export function tidyColour(name: string): string {
  const t = name.replace(/^\s*\d{2}\s+/, "").trim();
  return t === t.toUpperCase() ? t.toLowerCase().replace(/\b\w/g, (c) => c.toUpperCase()) : t;
}

function finish(p: Omit<Product, "colours" | "sizes" | "images"> & Partial<Product>): Product {
  const seen = new Set<string>();
  const colours: ProductColour[] = [];
  for (const c of p.colours ?? []) {
    const name = tidyColour(c.name);
    if (!name || seen.has(name.toLowerCase())) continue;
    seen.add(name.toLowerCase());
    colours.push({ name: name.slice(0, 40), image: c.image });
  }
  return {
    ...p,
    colours: colours.slice(0, 40),
    sizes: [...new Set((p.sizes ?? []).map((s) => s.trim()).filter(Boolean))].slice(0, 30),
    images: [...new Set(p.images ?? [])].slice(0, 12),
  };
}

async function get(url: string, signal: AbortSignal, accept?: string): Promise<Response> {
  try {
    return await fetch(url, { headers: accept ? { ...HEADERS, Accept: accept } : HEADERS, redirect: "follow", signal });
  } catch (e) {
    if (e instanceof DOMException && e.name === "TimeoutError") throw e;
    throw new UpstreamError(`fetch ${url} failed: ${String(e)}`);
  }
}

// ---------------------------------------------------------------- Uniqlo

/** Uniqlo's own product API, e.g. for https://www.uniqlo.com/au/en/products/E465185-000/00. */
export async function uniqlo(url: URL, signal: AbortSignal): Promise<Product | null> {
  if (!/(^|\.)uniqlo\.com$/.test(url.hostname)) return null;
  const m = url.pathname.match(/^\/([a-z]{2})\/([a-z]{2})\/products\/([A-Z]?\d{6}-\d{3})(?:\/(\d{2}))?/i);
  if (!m) return null;
  const [, region, lang, code, group] = m;
  const api = `https://${url.hostname}/${region}/api/commerce/v5/${lang}/products/${code}/price-groups/${group ?? "00"}/details?includeModelSize=false&httpFailure=true`;
  const res = await get(api, signal, "application/json");
  if (!res.ok) return null;
  const r = ((await res.json()) as { result?: Record<string, unknown> }).result;
  if (!r || typeof r !== "object") return null;
  return parseUniqlo(r, url, code!);
}

export function parseUniqlo(r: Record<string, unknown>, url: URL, code: string): Product | null {
  const name = clean(r.name);
  if (!name) return null;
  const digits = code.replace(/\D/g, "").slice(0, 6);
  const main = (r.images as { main?: unknown } | undefined)?.main;
  const imageFor = (display: string): string | null => {
    let found: unknown;
    if (Array.isArray(main)) {
      found = main.find((i) => i && typeof i === "object" && ((i as Record<string, unknown>).colorCode === display ||
        (i as Record<string, unknown>).colorCode === `COL${display}`));
    } else if (main && typeof main === "object") {
      found = (main as Record<string, unknown>)[display];
    }
    if (found && typeof found === "object") {
      const o = found as Record<string, unknown>;
      const u = abs(o.image ?? o.url, url);
      if (u) return u;
    }
    return digits ? `https://image.uniqlo.com/UQ/ST3/AsianCommon/imagesgoods/${digits}/item/goods_${display}_${digits}_3x4.jpg` : null;
  };
  const colours = (Array.isArray(r.colors) ? r.colors : []).flatMap((c) => {
    if (!c || typeof c !== "object") return [];
    const o = c as Record<string, unknown>;
    const n = clean(o.name, 40);
    const display = String(o.displayCode ?? String(o.code ?? "").replace(/^COL/, ""));
    return n ? [{ name: n, image: /^\d{2}$/.test(display) ? imageFor(display) : null }] : [];
  });
  const sizes = (Array.isArray(r.sizes) ? r.sizes : []).flatMap((s) =>
    s && typeof s === "object" && clean((s as Record<string, unknown>).name, 20) ? [clean((s as Record<string, unknown>).name, 20)!] : []);
  return finish({
    url: url.toString(), name, brand: "Uniqlo", category: guessCategory(name),
    colours, sizes, images: colours.flatMap((c) => (c.image ? [c.image] : [])), source: "uniqlo",
  });
}

// ---------------------------------------------------------------- Shopify

/** Shopify stores answer /products/<handle>.js with the product and its variants. */
export async function shopify(url: URL, signal: AbortSignal): Promise<Product | null> {
  const m = url.pathname.match(/^(.*\/products\/[^/]+?)(?:\.js|\.json)?\/?$/);
  if (!m) return null;
  const res = await get(`${url.origin}${m[1]}.js`, signal, "application/json");
  if (!res.ok || !(res.headers.get("Content-Type") ?? "").includes("json")) return null;
  try {
    return parseShopify((await res.json()) as Record<string, unknown>, url);
  } catch {
    return null;
  }
}

export function parseShopify(j: Record<string, unknown>, url: URL): Product | null {
  const name = clean(j.title);
  const options = Array.isArray(j.options) ? (j.options as Record<string, unknown>[]) : [];
  if (!name || !Array.isArray(j.variants)) return null;
  const optName = (o: Record<string, unknown>) => String(o.name ?? "").toLowerCase();
  const ci = options.findIndex((o) => /colou?r|shade/.test(optName(o)));
  const si = options.findIndex((o) => /size/.test(optName(o)));
  const colours: ProductColour[] = [];
  const sizes: string[] = [];
  for (const v of j.variants as Record<string, unknown>[]) {
    const c = ci >= 0 ? clean(v[`option${ci + 1}`], 40) : null;
    const s = si >= 0 ? clean(v[`option${si + 1}`], 20) : null;
    const img = abs((v.featured_image as Record<string, unknown> | null)?.src, url);
    if (c && !colours.some((x) => x.name === c)) colours.push({ name: c, image: img });
    else if (c && img) {
      const x = colours.find((x) => x.name === c);
      if (x && !x.image) x.image = img;
    }
    if (s) sizes.push(s);
  }
  const images = (Array.isArray(j.images) ? j.images : []).flatMap((i) => abs(i, url) ?? []);
  for (const c of colours) c.image ??= images[0] ?? null;
  return finish({
    url: url.toString(), name, brand: clean(j.vendor, 60), category: guessCategory(`${name} ${clean(j.type) ?? ""}`),
    colours, sizes, images, source: "shopify",
  });
}

// ---------------------------------------------------------------- Any page

/** schema.org Product / ProductGroup data and Open Graph tags in the page. */
export function parsePage(html: string, url: URL): Product | null {
  const products: Record<string, unknown>[] = [];
  const walk = (v: unknown) => {
    if (Array.isArray(v)) return v.forEach(walk);
    if (!v || typeof v !== "object") return;
    const o = v as Record<string, unknown>;
    const t = ([] as unknown[]).concat(o["@type"] ?? []).map(String);
    if (t.includes("Product") || t.includes("ProductGroup")) products.push(o);
    else if (o["@graph"]) walk(o["@graph"]);
  };
  for (const m of html.matchAll(/<script[^>]+application\/ld\+json[^>]*>([\s\S]*?)<\/script>/gi)) {
    try {
      walk(JSON.parse(m[1]!.trim()));
    } catch {
      // ignore broken blocks
    }
  }
  const meta = (prop: string) =>
    html.match(new RegExp(`<meta[^>]+(?:property|name)=["']${prop}["'][^>]+content=["']([^"']*)`, "i"))?.[1] ??
    html.match(new RegExp(`<meta[^>]+content=["']([^"']*)["'][^>]+(?:property|name)=["']${prop}["']`, "i"))?.[1];
  const imagesOf = (v: unknown): string[] =>
    ([] as unknown[]).concat(v ?? []).flatMap((i) => abs(typeof i === "object" && i ? (i as Record<string, unknown>).url : i, url) ?? []);
  const textOf = (v: unknown) => clean(typeof v === "object" && v ? (v as Record<string, unknown>).name : v, 60);

  const p = products.find((x) => ([] as unknown[]).concat(x["@type"]).includes("ProductGroup")) ?? products[0];
  const ogImage = abs(meta("og:image"), url);
  const name = clean(p?.name) ?? clean(meta("og:title"));
  if (!name) return null;
  const colours: ProductColour[] = [];
  const sizes: string[] = [];
  const variants = [p, ...([] as unknown[]).concat(p?.hasVariant ?? []), ...products.slice(1)].filter(Boolean) as Record<string, unknown>[];
  for (const v of variants) {
    const c = textOf(v.color);
    const img = imagesOf(v.image)[0] ?? null;
    if (c) {
      const x = colours.find((x) => x.name === c);
      if (!x) colours.push({ name: c, image: img });
      else x.image ??= img;
    }
    const s = textOf(v.size);
    if (s) sizes.push(s);
  }
  const images = [...imagesOf(p?.image), ...(ogImage ? [ogImage] : [])];
  for (const c of colours) c.image ??= images[0] ?? null;
  return finish({
    url: url.toString(), name, brand: textOf(p?.brand) ?? clean(meta("og:site_name"), 60),
    category: guessCategory(`${name} ${clean(p?.category) ?? ""}`), colours, sizes, images, source: p ? "schema.org" : "page",
  });
}

/** Visible text and image links of a page, for the AI model. */
export function pageDigest(html: string, url: URL): { text: string; images: string[] } {
  const images = [...html.matchAll(/<img[^>]+(?:data-src|src)=["']([^"']+)["']/gi)]
    .flatMap((m) => abs(m[1], url) ?? [])
    .filter((u) => !/sprite|logo|icon|pixel|\.svg|\.gif/i.test(u));
  const text = decodeEntities(
    html.replace(/<(script|style|noscript|svg)[\s\S]*?<\/\1>/gi, " ").replace(/<[^>]+>/g, " "),
  ).replace(/\s+/g, " ").trim();
  return { text: text.slice(0, 12000), images: [...new Set(images)].slice(0, 40) };
}

const PRODUCT_SCHEMA = {
  type: "object",
  additionalProperties: false,
  required: ["name", "brand", "category", "colours", "sizes"],
  properties: {
    name: { type: "string", description: "Product name without the colour, e.g. 'Oversized crew neck T-shirt'. Empty if no single product is shown." },
    brand: { anyOf: [{ type: "string" }, { type: "null" }] },
    category: { anyOf: [{ type: "string", enum: CATEGORIES }, { type: "null" }] },
    colours: {
      type: "array",
      description: "Every colour the product is sold in, with the image link that shows that colour if one is listed.",
      items: {
        type: "object", additionalProperties: false, required: ["name", "image"],
        properties: { name: { type: "string" }, image: { anyOf: [{ type: "string" }, { type: "null" }] } },
      },
    },
    sizes: { type: "array", items: { type: "string" }, description: "Sizes it is sold in, e.g. XS, S, M." },
  },
};

/** Asks the model to read the product off the page text. */
export async function readWithAi(env: Env, html: string, url: URL, signal: AbortSignal): Promise<Product | null> {
  if (!env.OPENAI_API_KEY) return null;
  const { text, images } = pageDigest(html, url);
  if (text.length < 40) return null;
  const res = await fetch(`${env.OPENAI_BASE_URL ?? "https://api.openai.com/v1"}/responses`, {
    method: "POST",
    signal,
    headers: { Authorization: `Bearer ${env.OPENAI_API_KEY}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: env.OPENAI_MODEL ?? "gpt-5.4-mini",
      instructions: "You read a clothing shop's product page and report the product's name, brand, category, " +
        "the colours it is sold in and its sizes. Use only what the page says. Image links must be copied from the list given.",
      input: `Page: ${url}\n\nImage links:\n${images.join("\n")}\n\nPage text:\n${text}`,
      text: { format: { type: "json_schema", name: "product", schema: PRODUCT_SCHEMA, strict: true } },
      max_output_tokens: 3000,
    }),
  });
  if (!res.ok) throw new UpstreamError(`OpenAI product read failed (${res.status})`);
  const out = (await res.json()) as { output?: { type: string; content?: { type: string; text?: string }[] }[] };
  const raw = (out.output ?? []).filter((o) => o.type === "message").flatMap((o) => o.content ?? [])
    .find((c) => c.type === "output_text")?.text;
  if (!raw) return null;
  const j = JSON.parse(raw) as { name: string; brand: string | null; category: string | null; colours: ProductColour[]; sizes: string[] };
  const name = clean(j.name);
  if (!name) return null;
  const allowed = new Set(images);
  return finish({
    url: url.toString(), name, brand: clean(j.brand, 60),
    category: j.category && CATEGORIES.includes(j.category) ? j.category : guessCategory(name),
    colours: j.colours.map((c) => ({ name: c.name, image: c.image && allowed.has(c.image) ? c.image : null })),
    sizes: j.sizes, images: images.slice(0, 6), source: "ai",
  });
}

export function guessCategory(text: string): string | null {
  const t = text.toLowerCase();
  const rules: [RegExp, string][] = [
    [/\b(dress|jumpsuit|playsuit|overall)/, "onePiece"],
    [/\b(swim|bikini|boardshort|trunks)/, "swimwear"],
    [/\b(pyjama|pajama|sleep|nightie|robe)/, "sleepwear"],
    [/\b(jacket|coat|parka|blazer|puffer|gilet|vest|trench|anorak)/, "outerwear"],
    [/\b(shoe|sneaker|trainer|boot|sandal|loafer|heel|slide|thong|flats?\b|mule|oxford)/, "shoes"],
    [/\b(bag|tote|backpack|clutch|wallet|pouch)/, "bag"],
    [/\b(hat|cap|beanie|scarf|belt|sock|glove|sunglass|tie|watch|necklace|earring)/, "accessory"],
    [/\b(jean|pant|trouser|short|skirt|chino|legging|jogger|track ?pant)/, "bottom"],
    [/\b(t-shirt|tee|shirt|top|blouse|polo|sweater|jumper|hoodie|sweatshirt|cardigan|knit|tank|singlet|camisole)/, "top"],
  ];
  return rules.find(([r]) => r.test(t))?.[1] ?? null;
}

/** Everything above, in order. */
export async function readProduct(env: Env, url: URL, signal: AbortSignal): Promise<Product> {
  const special = (await uniqlo(url, signal).catch(() => null)) ?? (await shopify(url, signal).catch(() => null));
  if (special && special.colours.length > 0) return special;

  const res = await get(url.toString(), signal);
  if (!res.ok) {
    if (special) return special;
    throw new ApiError(502, `The shop's page didn't open for Wearwise (error ${res.status}). Add the item yourself instead.`);
  }
  const html = (await res.text()).slice(0, MAX_HTML);
  const page = parsePage(html, new URL(res.url || url.toString()));
  if (page && page.colours.length > 0) return page;
  const ai = await readWithAi(env, html, url, signal).catch((e) => {
    console.warn("AI product read failed:", String(e));
    return null;
  });
  if (ai && (ai.colours.length > 0 || !page)) return { ...ai, images: ai.images.length ? ai.images : page?.images ?? [] };
  const best = page ?? special;
  if (!best) throw new ApiError(422, "Couldn't find a product on that page. Add the item yourself instead.");
  return best;
}

/** Downloads one product picture for the app (shops don't allow the browser to fetch them directly). */
export async function fetchImage(url: URL, signal: AbortSignal): Promise<Response> {
  const res = await get(url.toString(), signal, "image/jpeg,image/png,image/webp,image/*;q=0.8");
  if (!res.ok) throw new ApiError(502, "Couldn't download that picture.");
  if (Number(res.headers.get("Content-Length") ?? 0) > MAX_IMAGE) throw new ApiError(413, "That picture is too large.");
  const bytes = new Uint8Array(await res.arrayBuffer());
  if (bytes.length > MAX_IMAGE) throw new ApiError(413, "That picture is too large.");
  const jpeg = bytes[0] === 0xff && bytes[1] === 0xd8;
  const png = bytes[0] === 0x89 && bytes[1] === 0x50;
  const webp = bytes[8] === 0x57 && bytes[9] === 0x45 && bytes[10] === 0x42 && bytes[11] === 0x50;
  if (!jpeg && !png && !webp) throw new ApiError(422, "That link isn't a JPEG, PNG or WebP picture.");
  return new Response(bytes, {
    headers: { "Content-Type": jpeg ? "image/jpeg" : png ? "image/png" : "image/webp", "Cache-Control": "no-store" },
  });
}
