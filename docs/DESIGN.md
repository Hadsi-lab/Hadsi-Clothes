# Outfit Picker App – Design Document (v0.1)

Working name: **Wearwise** (see `docs/NAMES.md` for alternatives).
Launch market: Australia. Platforms: iOS, Android, desktop web.

---

## 1. Goals

1. Users catalogue the clothes, shoes and accessories they own by photographing them.
2. Users create a body profile from photos of themselves.
3. The app suggests outfits for an event, activity, weather and location.
4. Users rate, save, edit and build outfits by hand.
5. The app shows similar or complementary items from stores the user can buy from.
6. Data belongs to the user and lives in their own Google Drive or OneDrive.

Out of scope for MVP: social feed, in-app checkout, resale marketplace.

---

## 2. Users and personas

| Persona | Need |
|---|---|
| Busy professional | "What do I wear to work tomorrow? It's 14°C and raining." |
| Event-goer | "Wedding in the Hunter Valley in March: what works, what do I need to buy?" |
| Parent | Manages kids' wardrobes (sub-profiles), tracks outgrown items. |
| Style explorer | Wants to follow current trends using what they already own. |

One account can hold several **profiles** (self, partner, kids). Kids' profiles have no self-photos by default and no shopping recommendations without a parent's opt-in.

---

## 3. Core features

### 3.1 Sign-in and sync
- Sign in with **Google** or **Microsoft (personal/OneDrive)** via OAuth 2.0 / OpenID Connect.
- The account you sign in with decides where data is stored:
  - Google → Google Drive **appDataFolder** (hidden, app-only) plus a visible `Wearwise/Photos` folder if the user wants to see their photos.
  - Microsoft → OneDrive **App Folder** (`/drive/special/approot`).
- Offline-first: local database on the device, synced to the Drive in the background.
- Can switch storage provider later (export/import).

### 3.2 Wardrobe catalogue
- **Multi-photo capture** per item: front, back, label/tag, detail close-up, and optionally the item worn.
- Guided camera overlay ("lay flat", "hang on door", "show the label").
- Automatic processing:
  - Background removal (on-device) → clean cut-out image.
  - Auto-tagging: category, sub-category, primary/secondary colours, pattern, material (from the label photo via OCR), brand (OCR), season, formality.
  - User confirms or edits tags.
- Bulk mode: snap 20 items in a row, review tags afterwards.
- Item fields: name, category, colours, pattern, fabric, brand, size, purchase date/price (optional), care notes, condition, "favourite", "needs repair", "outgrown".
- Item stats: times worn, last worn, cost-per-wear.

Categories: Tops, Bottoms, Dresses/One-piece, Outerwear, Shoes, Bags, Accessories (belts, hats, scarves, jewellery, watches, sunglasses), Activewear, Swimwear, Sleepwear.

### 3.3 Body profile
- User takes several photos: front, side, back, full-length, plus a face/upper-body shot.
- Captures: height (entered), body shape estimate, skin undertone (for colour advice), hair colour.
- Used for:
  - Colour suitability ("warm palette suits you").
  - Fit/silhouette advice.
  - **Outfit preview**: items layered over the user's photo (2D compositing for MVP; AI virtual try-on in a later phase).
- Photos stay in the user's Drive. The body photos are sent to AI services only with explicit, separate consent.

### 3.4 Outfit generation
Inputs (context):
- **Event / occasion**: work, interview, wedding, funeral, date, party, casual, travel, gym, beach…
- **Activity**: walking a lot, sitting all day, outdoor, dancing…
- **Weather**: pulled automatically for the date and location (temperature, rain, wind, UV), editable.
- **Location**: city/venue, which shapes local style norms and store availability.
- **Dress code** (optional): black tie, cocktail, smart casual, etc.
- **Mood / style preference**: classic, minimal, bold, trendy.

Output: 3–5 suggested outfits, each with:
- Items from the user's wardrobe (top, bottom/dress, outerwear, shoes, accessories).
- A one-line reason ("Navy and tan works for a smart-casual lunch; the jacket covers the 15°C afternoon").
- Optional "**Complete the look**" items from stores where the wardrobe has a gap.

### 3.5 Editing and manual building
- Swap any slot (e.g. "change the top"): shows ranked alternatives from the wardrobe, then from stores.
- **Change an attribute**: e.g. "same shirt in white". Searches the wardrobe first, then stores. A colour-recolour preview shows the idea before you buy.
- Lock items ("keep these shoes") and regenerate the rest.
- **Build from scratch**: drag-and-drop canvas (desktop) or slot-based picker (mobile).

### 3.6 Rating, saving and recall
- Rate outfits 1–5 stars plus quick tags ("too formal", "loved it", "uncomfortable").
- Save to collections: "Work", "Weddings", "Summer holiday".
- Calendar: plan outfits for upcoming days; optional link to Google/Outlook calendar to pull in events.
- "Wore it" log, so the app avoids repeating outfits for the same group of people.
- Ratings and swaps feed the personal recommendation model.

### 3.7 Shopping and stores
- **Store selection**:
  - Checklist of specific stores the user likes.
  - Category filters: **Men / Women / Kids / Unisex**, plus price tier (budget, mid, premium, luxury), and values (sustainable, Australian-made).
- **Location-aware**: shows stores with physical branches near the user, and online stores that deliver to their postcode.
- Product cards: image, price, sizes, store, link out (affiliate link). No in-app checkout for MVP.
- "Find similar" from any wardrobe item, and "fill the gap" suggestions ("you have no neutral belt").
- Wishlist and price-drop alerts.

Initial Australian store list (subject to feed/affiliate availability):
THE ICONIC, Myer, David Jones, Country Road, Witchery, Trenery, M.J. Bale, Politix, Cotton On (incl. Cotton On Kids), Uniqlo AU, Zara AU, H&M AU, Target AU, Kmart, Big W, Seed Heritage, Bonds, Peter Alexander, General Pants, Glue Store, Platypus, Hype DC, Rebel.

### 3.8 Trend intelligence
- **Base style rules**: colour theory, formality matching, silhouette balance, pattern mixing, seasonality, dress-code rules.
- **Current trends**: an ingestion pipeline reads fashion media (e.g. GQ, Vogue, Harper's Bazaar, Esquire, Australian outlets), runway reports and retailer "new in" feeds, and pulls out **structured trend signals** (e.g. "wide-leg trousers ↑", "burgundy ↑", "skinny jeans ↓"), split by men/women/kids and region.
- Signals are summaries, not copied articles. Show attribution links where a source is cited. Respect each site's terms and robots.txt, and prefer licensed feeds/APIs where available.
- Users set how "trendy vs. classic" suggestions should be (slider).

---

## 4. Key screens

| # | Screen | Mobile | Desktop web |
|---|---|---|---|
| 1 | Welcome / Sign in (Google, Microsoft) | ✓ | ✓ |
| 2 | Onboarding: profiles, body photos, style quiz, store picks | ✓ | ✓ |
| 3 | Home / "Today": weather plus today's outfit suggestions | ✓ | ✓ |
| 4 | Wardrobe grid (filter by category, colour, season) | ✓ | ✓ multi-column |
| 5 | Add item (camera, multi-photo, review tags) | ✓ primary | upload from files |
| 6 | Item detail (photos, tags, stats, "find similar") | ✓ | ✓ |
| 7 | Outfit request (event, activity, date, location, dress code) | ✓ | ✓ |
| 8 | Outfit results (swipe cards on mobile, grid on desktop) | ✓ | ✓ |
| 9 | Outfit editor (slot swap, attribute change, lock, preview on me) | ✓ | ✓ drag-and-drop canvas |
| 10 | Saved outfits and collections | ✓ | ✓ |
| 11 | Planner / calendar | ✓ | ✓ |
| 12 | Shop (stores, filters, results, wishlist) | ✓ | ✓ |
| 13 | Settings (storage, privacy, profiles, stores, subscription) | ✓ | ✓ |

Navigation (mobile bottom bar): **Today · Wardrobe · Create (+) · Outfits · Shop**.
Desktop: left sidebar with the same sections; editor uses a split view (wardrobe on the left, canvas on the right).

---

## 5. Architecture

### 5.1 Recommended stack
**Flutter** (Dart): one codebase for iOS, Android and web, good camera and image handling, consistent UI on all three.

| Layer | Choice |
|---|---|
| Client | Flutter 3.x, Riverpod (state), go_router, Drift (SQLite; IndexedDB/WASM on web) |
| On-device ML | Background removal (MediaPipe / ML Kit selfie & subject segmentation), colour extraction |
| Auth | Google Sign-In, MSAL (Microsoft) → OIDC tokens |
| User data storage | Google Drive API v3 (appDataFolder) / Microsoft Graph (OneDrive approot) |
| Backend (stateless, no user wardrobe stored) | Python FastAPI on Cloud Run or Azure Container Apps |
| AI services | Vision-language model for tagging and explanations; image embeddings (CLIP-style) for similarity; LLM for outfit reasoning |
| Catalogue and trends DB | Postgres + pgvector (store products, trend signals; no personal data) |
| Weather | Open-Meteo (free, global) or a commercial provider |
| Product feeds | Affiliate networks with AU coverage: Commission Factory, Rakuten Advertising, Impact, Awin; direct retailer feeds where offered |
| Payments (later) | App Store / Google Play subscriptions + Stripe for web (via RevenueCat) |

### 5.2 Data flow

```
 [Device]                                   [User's Drive]
  Camera → on-device cut-out & colours  ──►  photos/, wardrobe.json, outfits.json
  Local SQLite (Drift) ◄──── sync ────►      (appDataFolder / OneDrive approot)
        │
        │  (item image thumbnail + tags, transient; no storage)
        ▼
 [Wearwise API]  ── tagging / embeddings / outfit reasoning
        │
        ├── Trend DB  (from media ingestion pipeline)
        ├── Product catalogue + vector index (from affiliate feeds)
        └── Weather API
```

- The **user's Drive is the source of truth** for wardrobe, outfits, ratings and photos.
- The backend processes requests **transiently** and keeps no personal data. Logs are scrubbed.
- Item **embeddings** are computed once and stored with the item in the user's Drive, so later outfit requests send vectors and tags, not photos.

### 5.3 Data model (stored as JSON + images in user's Drive)

```
Profile      { id, name, type: adult|child, gender_pref: men|women|kids|any,
               height_cm, body_shape, undertone, photos[], style_prefs{}, sizes{} }
Item         { id, profile_id, category, subcategory, colours[], pattern, material,
               brand, size, season[], formality(1-5), photos[], cutout, embedding[],
               purchase{date,price,store}, status: active|repair|outgrown|donated,
               wear_log[], created_at, updated_at }
Outfit       { id, profile_id, items[{slot, item_id | product_ref}], context{event,
               activity, weather, location, date, dress_code}, source: ai|manual,
               rating, tags[], collection_ids[], worn_dates[] }
Collection   { id, name, outfit_ids[] }
StorePrefs   { selected_store_ids[], categories[men|women|kids], price_tiers[], values[] }
```

Sync: each record carries `updated_at` and `device_id`; conflicts resolved last-write-wins per record. Photos are immutable files, named by content hash.

### 5.4 Recommendation engine
1. **Filter** the wardrobe by context: weather (warmth score, waterproof), formality, season, item status.
2. **Generate** candidate outfits from slot templates (top+bottom+shoes, dress+shoes, +outerwear if cold, +accessories).
3. **Score** each candidate:
   - Compatibility model (learned item-pair compatibility, colour harmony, pattern clash rules).
   - Context fit (dress code, activity, weather).
   - Trend alignment (weighted by the user's trendy/classic slider).
   - Personal preference (ratings, swaps, wear history).
   - Novelty (avoid recent repeats).
4. **Explain**: an LLM writes a short reason for each suggestion.
5. **Gap fill**: if the best outfit is missing a slot or scores low, query the product vector index, filtered by selected stores, category, region and price.

Learning: start with rules plus the general compatibility model. Personalise with lightweight per-user preference weights computed on-device and stored in the Drive.

---

## 6. Privacy, security and compliance (Australia)
- **Privacy Act 1988 / APPs**: clear privacy policy, purpose-limited collection, access and deletion rights.
- Body photos are treated as **sensitive**: separate opt-in, never used for model training, never stored server-side.
- Kids' profiles: parent-controlled, no body photos by default, no targeted shopping.
- OAuth scopes kept minimal: `drive.appdata` (Google), `Files.ReadWrite.AppFolder` (Microsoft).
- **Delete everything** button: removes the app folder from the Drive and revokes tokens.
- Affiliate links disclosed (ACCC guidance).
- Trend content: summaries and signals with attribution, not reproduced articles.

---

## 7. Monetisation options
| Tier | Includes |
|---|---|
| **Free** | Up to ~75 items, 1 profile, 5 AI outfit requests/day, shopping suggestions (affiliate revenue) |
| **Premium** (~A$6.99/mo or A$59/yr) | Unlimited items and requests, family profiles, try-on preview, planner + calendar sync, trend reports, price alerts |
| **Later** | Stylist marketplace, brand partnerships, sponsored "complete the look" placements (clearly labelled) |

---

## 8. Roadmap

| Phase | Scope |
|---|---|
| **0. Prototype** (4–6 wks) | Clickable UI, sign-in, Drive storage spike, on-device cut-out test |
| **1. MVP** (3 months) | Wardrobe capture + auto-tag, body profile (basic), weather-aware outfit suggestions, rate/save, manual builder, AU store "find similar" via 1–2 affiliate feeds, iOS/Android/web |
| **2. Smart** | Trend ingestion, personalisation, attribute change ("in white"), planner, calendar sync, kids profiles |
| **3. Premium** | Virtual try-on, price alerts, subscriptions, more regions |

---

## 9. Open questions / risks
1. **Drive-only storage** makes cross-user features and fast server-side search harder; AI calls need thumbnails sent per request. Acceptable for MVP; revisit hybrid if latency or cost hurts.
2. **Product feed access**: affiliate approval is per retailer; some (e.g. Zara, Uniqlo) may not offer feeds. Start with THE ICONIC, Myer, David Jones via networks.
3. **Trend source licensing**: confirm terms with publishers before ingesting at scale.
4. **Virtual try-on quality** varies; launch with 2D overlay and label it a preview.
5. **Trademark check** on the final app name (IP Australia, USPTO, app stores, domains).
