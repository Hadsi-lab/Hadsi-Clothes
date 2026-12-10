// End-to-end tests against `wrangler dev` (local workerd), with a fake OpenAI.
// Run: npm test

import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import http from "node:http";

const JPEG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(400, 7)]);
const PNG = Buffer.concat([Buffer.from([0x89, 0x50, 0x4e, 0x47]), Buffer.alloc(400, 7)]);
const calls = [];
let fake, worker, base;
let failNext = false;

function fakeOpenAI() {
  return http.createServer((req, res) => {
    const chunks = [];
    req.on("data", (c) => chunks.push(c));
    req.on("end", () => {
      const body = Buffer.concat(chunks);
      calls.push({ path: req.url, headers: req.headers, body });
      res.setHeader("Content-Type", "application/json");
      if (failNext) {
        failNext = false;
        res.statusCode = 500;
        return res.end(JSON.stringify({ error: { message: "boom" } }));
      }
      if (req.url === "/v1/responses") {
        const tags = {
          is_clothing: true, name: "  Navy   linen shirt ", category: "top", colours: ["Navy", "white", "mauve", "navy"],
          pattern: "plain", formality: 9, warmth: 2, waterproof: false, activewear: false,
          seasons: ["summer", "autumn", "winter", "spring"], brand: null, size: "M", material: null, confidence: "high",
        };
        return res.end(JSON.stringify({ output: [{ type: "message", content: [{ type: "output_text", text: JSON.stringify(tags) }] }] }));
      }
      if (req.url === "/v1/images/edits") return res.end(JSON.stringify({ data: [{ b64_json: "/9j/AAAA" }] }));
      res.statusCode = 404;
      res.end("{}");
    });
  });
}

before(async () => {
  fake = fakeOpenAI();
  await new Promise((r) => fake.listen(0, "127.0.0.1", r));
  const port = 8900 + Math.floor(Math.random() * 90);
  base = `http://127.0.0.1:${port}`;
  const vars = {
    DEV_ALLOW_ANONYMOUS: "1",
    OPENAI_BASE_URL: `http://127.0.0.1:${fake.address().port}/v1`,
    OPENAI_API_KEY: "sk-test",
    DAILY_TRYON_LIMIT: "2",
    SESSION_KEY: "test-session-key-test-session-key-0123",
  };
  const args = ["dev", "--port", String(port), "--ip", "127.0.0.1", "--persist-to", ".wrangler/test-state"];
  for (const [k, v] of Object.entries(vars)) args.push("--var", `${k}:${v}`);
  worker = spawn("node_modules/.bin/wrangler", args, {
    stdio: ["ignore", "pipe", "pipe"],
    detached: true, // its own process group, so after() stops workerd too
    env: { ...process.env, WRANGLER_SEND_METRICS: "false", CLOUDFLARE_CF_FETCH_ENABLED: "false" },
  });
  let log = "";
  worker.stdout.on("data", (d) => (log += d));
  worker.stderr.on("data", (d) => (log += d));
  for (let i = 0; i < 240; i++) {
    try {
      if ((await fetch(`${base}/health`)).ok) return;
    } catch {}
    await new Promise((r) => setTimeout(r, 500));
  }
  throw new Error(`wrangler dev didn't start:\n${log}`);
}, { timeout: 150_000 });

after(() => {
  if (worker) process.kill(-worker.pid, "SIGTERM");
  fake?.close();
});

const post = (path, body, headers = {}) =>
  fetch(`${base}${path}`, { method: "POST", headers: { "Content-Type": "application/json", ...headers }, body: JSON.stringify(body) });

function tryOnForm(meta, { person = 2, pieces = {}, reference = false } = {}) {
  const f = new FormData();
  f.set("meta", JSON.stringify(meta));
  for (let i = 0; i < person; i++) f.append("person", new Blob([JPEG], { type: "image/jpeg" }), `me-${i}.jpg`);
  for (const [i, bytes] of Object.entries(pieces)) f.set(`piece_${i}`, new Blob([bytes]), `piece.bin`);
  if (reference) f.set("reference", new Blob([JPEG], { type: "image/jpeg" }), "ref.jpg");
  return f;
}

const meta = (extra = {}) => ({
  pieces: [
    { slot: "top", description: "Navy linen shirt", colour: "navy", hasPhoto: true },
    { slot: "bottom", description: "Chinos", colour: "beige", hasPhoto: false },
  ],
  pose: "walking", scene: "cafe", angle: "side", height_cm: 178, weight_kg: 80,
  body_shape: "rectangle (shoulders, waist and hips about even)", consent: true, ...extra,
});

test("health and the web app", async () => {
  assert.deepEqual(await (await fetch(`${base}/health`)).json(), { status: "ok" });
  const home = await fetch(`${base}/`);
  assert.equal(home.status, 200);
  assert.match(await home.text(), /flutter/i);
  const deep = await fetch(`${base}/wardrobe/123`); // app route: served the app, not a 404
  assert.equal(deep.status, 200);
  assert.match(await deep.text(), /flutter/i);
});

test("unknown API path is a JSON 404", async () => {
  const res = await post("/v1/nope", {});
  assert.equal(res.status, 404);
  assert.equal((await res.json()).detail, "Not found.");
});

test("tag-item returns cleaned-up tags", async () => {
  calls.length = 0;
  const res = await post("/v1/tag-item", { photos: [JPEG.toString("base64"), PNG.toString("base64")] });
  assert.equal(res.status, 200);
  const { tags, provider, model } = await res.json();
  assert.equal(provider, "openai");
  assert.equal(model, "gpt-5.4-mini");
  assert.equal(tags.name, "Navy linen shirt");
  assert.deepEqual(tags.colours, ["navy", "white"]);
  assert.equal(tags.formality, 5);
  assert.deepEqual(tags.seasons, []);
  const sent = JSON.parse(calls[0].body.toString());
  assert.equal(calls[0].headers.authorization, "Bearer sk-test");
  assert.equal(sent.text.format.strict, true);
  const images = sent.input[0].content.filter((c) => c.type === "input_image").map((c) => c.image_url.split(",")[0]);
  assert.deepEqual(images, ["data:image/jpeg;base64", "data:image/png;base64"]);
});

test("tag-item rejects things that aren't photos", async () => {
  const res = await post("/v1/tag-item", { photos: [Buffer.alloc(200, 65).toString("base64")] });
  assert.equal(res.status, 400);
  assert.match((await res.json()).detail, /JPEG, PNG or WebP/);
  assert.equal((await post("/v1/tag-item", { photos: [] })).status, 400);
  assert.equal((await post("/v1/tag-item", { photos: Array(6).fill(JPEG.toString("base64")) })).status, 400);
});

test("tag-item reports AI failures kindly", async () => {
  failNext = true;
  const res = await post("/v1/tag-item", { photos: [JPEG.toString("base64")] });
  assert.equal(res.status, 502);
  assert.match((await res.json()).detail, /Couldn't tag/);
});

test("a token from an unknown provider is refused", async () => {
  const res = await post("/v1/tag-item", { photos: [JPEG.toString("base64")] }, { Authorization: "Bearer x", "X-Wearwise-Provider": "yahoo" });
  assert.equal(res.status, 401);
});

test("try-on sends photos and the prompt, checks input, and enforces the daily limit", async () => {
  // Bad requests don't use up the limit.
  const noConsent = await fetch(`${base}/v1/try-on`, { method: "POST", body: tryOnForm(meta({ consent: false }), { pieces: { 0: JPEG } }) });
  assert.equal(noConsent.status, 400);
  const missingPiece = await fetch(`${base}/v1/try-on`, { method: "POST", body: tryOnForm(meta()) });
  assert.equal(missingPiece.status, 400);
  const badWeight = await fetch(`${base}/v1/try-on`, { method: "POST", body: tryOnForm(meta({ weight_kg: 900 }), { pieces: { 0: JPEG } }) });
  assert.equal(badWeight.status, 400);
  const badScene = await fetch(`${base}/v1/try-on`, { method: "POST", body: tryOnForm(meta({ scene: "moon" }), { pieces: { 0: JPEG } }) });
  assert.equal(badScene.status, 400);

  // A failed picture is given back.
  failNext = true;
  const failed = await fetch(`${base}/v1/try-on`, { method: "POST", body: tryOnForm(meta(), { pieces: { 0: PNG } }) });
  assert.equal(failed.status, 502);

  calls.length = 0;
  const ok = await fetch(`${base}/v1/try-on`, { method: "POST", body: tryOnForm(meta(), { pieces: { 0: PNG }, reference: true }) });
  assert.equal(ok.status, 200);
  assert.deepEqual(await ok.json(), { image: "/9j/AAAA", model: "gpt-image-2", quality: "full" });
  const sent = calls[0].body.toString("latin1");
  assert.equal(sent.match(/name="image\[\]"/g).length, 4); // 2 of the person, 1 piece, 1 reference
  assert.match(sent, /filename="ref-2\.png"\r\nContent-Type: image\/png/); // type taken from the bytes
  assert.match(sent, /name="model"\r\n\r\ngpt-image-2/);
  assert.match(sent, /Images 1 to 2 show the person/);
  assert.match(sent, /They are about 178 cm tall\./);
  assert.match(sent, /They weigh about 80 kg\./);
  assert.match(sent, /They describe their body shape as rectangle \(shoulders, waist and hips about even\)\./);
  assert.match(sent, /- top: Navy linen shirt - match image 3 exactly/);
  assert.match(sent, /- bottom: Chinos \(beige\)\r?\n/);
  assert.match(sent, /The last image is an earlier picture/);
  assert.match(sent, /Pose: walking mid-stride/);
  assert.match(sent, /Setting: a bright cafe/);
  assert.match(sent, /Side profile/);
  assert.match(sent, /name="safety_identifier"\r\n\r\n[0-9a-f]{32}\r\n/);
  assert.match(sent, /name="quality"\r\n\r\nmedium\r\n/);

  const second = await fetch(`${base}/v1/try-on`, { method: "POST", body: tryOnForm(meta(), { pieces: { 0: JPEG } }) });
  assert.equal(second.status, 200);
  const third = await fetch(`${base}/v1/try-on`, { method: "POST", body: tryOnForm(meta(), { pieces: { 0: JPEG } }) });
  assert.equal(third.status, 429);

  // Quick drafts have their own, larger limit, and use low quality.
  calls.length = 0;
  const draft = await fetch(`${base}/v1/try-on`, { method: "POST", body: tryOnForm(meta({ quality: "draft" }), { pieces: { 0: JPEG } }) });
  assert.equal(draft.status, 200);
  assert.equal((await draft.json()).quality, "draft");
  assert.match(calls[0].body.toString("latin1"), /name="quality"\r\n\r\nlow\r\n/);
  const bad = await fetch(`${base}/v1/try-on`, { method: "POST", body: tryOnForm(meta({ quality: "ultra" }), { pieces: { 0: JPEG } }) });
  assert.equal(bad.status, 400);
});

test("sharpening a draft asks for the same picture at full quality", async () => {
  calls.length = 0;
  const res = await fetch(`${base}/v1/try-on`, {
    method: "POST", body: tryOnForm(meta({ quality: "draft", refine: true }), { pieces: { 0: JPEG }, reference: true }),
  });
  assert.equal(res.status, 200);
  const sent = calls[0].body.toString("latin1");
  assert.match(sent, /quick draft of this exact picture/);
  assert.doesNotMatch(sent, /only the camera angle changes/);
});

test("product links must be shop web pages", async () => {
  for (const url of ["not a link", "ftp://shop.com/x", "https://localhost/x", "https://10.0.0.1/x", 42]) {
    const res = await post("/v1/product", { url });
    assert.equal(res.status, 400, String(url));
  }
  assert.equal((await post("/v1/product-image", { url: "https://127.0.0.1/a.jpg" })).status, 400);
});

test("Google stay-signed-in refuses bad sessions and needs setup", async () => {
  const refresh = await post("/v1/auth/google/refresh", { session: "not-a-real-session-value-at-all" });
  assert.equal(refresh.status, 401);
  const exchange = await post("/v1/auth/google/exchange", { code: "4/abcdefghijklmnop" });
  assert.equal(exchange.status, 503); // no client ID or secret configured
  const out = await post("/v1/auth/google/signout", { session: "nope" });
  assert.deepEqual(await out.json(), { ok: true });
});
