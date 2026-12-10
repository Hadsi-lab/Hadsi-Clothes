// Unit tests for reading product pages (src/product.ts), bundled with esbuild.

import { test, before } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

let P;
before(async () => {
  const out = join(mkdtempSync(join(tmpdir(), "wearwise-")), "product.mjs");
  execFileSync("node_modules/.bin/esbuild", ["src/product.ts", "--bundle", "--format=esm", "--platform=neutral", `--outfile=${out}`, "--log-level=error"]);
  P = await import(pathToFileURL(out).href);
});

test("Uniqlo: colours with their pictures, and sizes", () => {
  const url = new URL("https://www.uniqlo.com/au/en/products/E465185-000/00");
  const p = P.parseUniqlo({
    name: "AIRism Cotton Oversized Crew Neck Half Sleeve T-Shirt",
    colors: [{ code: "COL09", displayCode: "09", name: "09 BLACK" }, { code: "COL00", displayCode: "00", name: "WHITE" },
      { code: "COL69", displayCode: "69", name: "NAVY" }],
    sizes: [{ code: "SMA003", displayCode: "003", name: "S" }, { name: "M" }, { name: "L" }],
    images: { main: { "09": { image: "https://image.uniqlo.com/UQ/ST3/au/imagesgoods/465185/item/augoods_09_465185_3x4.jpg" } } },
  }, url, "E465185-000");
  assert.equal(p.brand, "Uniqlo");
  assert.equal(p.category, "top");
  assert.deepEqual(p.colours.map((c) => c.name), ["Black", "White", "Navy"]);
  assert.match(p.colours[0].image, /augoods_09_465185/);
  assert.equal(p.colours[1].image, "https://image.uniqlo.com/UQ/ST3/AsianCommon/imagesgoods/465185/item/goods_00_465185_3x4.jpg");
  assert.deepEqual(p.sizes, ["S", "M", "L"]);
});

test("Shopify: colour and size options from variants", () => {
  const p = P.parseShopify({
    title: "Linen Shirt", vendor: "Example Co", type: "Shirts",
    options: [{ name: "Size" }, { name: "Colour" }],
    variants: [
      { option1: "S", option2: "Sand", featured_image: { src: "//cdn.example.com/sand.jpg" } },
      { option1: "M", option2: "Sand", featured_image: null },
      { option1: "S", option2: "Navy", featured_image: null },
    ],
    images: ["//cdn.example.com/main.jpg"],
  }, new URL("https://shop.example.com/products/linen-shirt"));
  assert.deepEqual(p.colours, [{ name: "Sand", image: "https://cdn.example.com/sand.jpg" }, { name: "Navy", image: "https://cdn.example.com/main.jpg" }]);
  assert.deepEqual(p.sizes, ["S", "M"]);
  assert.equal(p.brand, "Example Co");
  assert.equal(p.category, "top");
});

test("Any page: schema.org ProductGroup variants", () => {
  const html = `<html><head><meta property="og:image" content="https://x.com/og.jpg">
  <script type="application/ld+json">${JSON.stringify({
    "@context": "https://schema.org", "@type": "ProductGroup", name: "Chunky Knit Jumper", brand: { name: "Knits &amp; Co" },
    hasVariant: [
      { "@type": "Product", color: "Oatmeal", size: "S", image: "/img/oat.jpg" },
      { "@type": "Product", color: "Oatmeal", size: "M" },
      { "@type": "Product", color: "Forest Green", size: "M", image: ["/img/green.jpg"] },
    ],
  })}</script></head><body></body></html>`;
  const p = P.parsePage(html, new URL("https://x.com/p/1"));
  assert.equal(p.name, "Chunky Knit Jumper");
  assert.equal(p.brand, "Knits & Co");
  assert.deepEqual(p.colours, [{ name: "Oatmeal", image: "https://x.com/img/oat.jpg" }, { name: "Forest Green", image: "https://x.com/img/green.jpg" }]);
  assert.deepEqual(p.sizes, ["S", "M"]);
  assert.equal(p.category, "top");
});

test("Any page: just Open Graph tags", () => {
  const p = P.parsePage(`<meta property="og:title" content="Leather Loafers"><meta content="https://x.com/l.jpg" property="og:image">`, new URL("https://x.com/a"));
  assert.equal(p.name, "Leather Loafers");
  assert.deepEqual(p.images, ["https://x.com/l.jpg"]);
  assert.equal(p.colours.length, 0);
  assert.equal(p.category, "shoes");
  assert.equal(P.parsePage("<p>nothing</p>", new URL("https://x.com/a")), null);
});

test("page digest drops scripts and keeps product pictures", () => {
  const d = P.pageDigest(`<script>var a=1</script><h1>Tee</h1><img src="/a.jpg"><img src="/logo.svg">`, new URL("https://x.com/"));
  assert.equal(d.text, "Tee");
  assert.deepEqual(d.images, ["https://x.com/a.jpg"]);
});

test("links are checked", () => {
  assert.equal(P.checkUrl("http://www.uniqlo.com/au/en/products/E465185-000/00").protocol, "https:");
  assert.throws(() => P.checkUrl("https://192.168.1.1/x"));
  assert.throws(() => P.checkUrl("javascript:alert(1)"));
});
