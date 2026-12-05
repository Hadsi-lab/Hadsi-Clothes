# Wearwise app

Flutter app for iOS, Android and the web. The design is in [`../docs/DESIGN.md`](../docs/DESIGN.md).

## Run it

Needs Flutter 3.50 or later.

```bash
cd app
flutter pub get
flutter run -d chrome      # web
flutter run                # connected phone or simulator
flutter test
```

To try suggestions straight away: **Continue without an account → Settings (gear on Today) → Load sample wardrobe**.

## What works (slice 1)

| Area | Status |
|---|---|
| Sign-in screen, guest mode | Works. Google and Microsoft buttons need OAuth client IDs (see below). |
| Wardrobe: add/edit/delete items, several photos each (camera or gallery), colours, pattern, formality, warmth, seasons, waterproof, activewear, status | Works. Stored on the device. |
| Plain-language outfit requests ("Picnic on Saturday afternoon, indoors, 20 degrees, no rain") turned into editable details | Works (rule-based parser). |
| Outfit suggestions from your wardrobe, with reasons | Works (rule-based recommender, learns from your star ratings). |
| Swap a piece, try a piece in another colour, add or remove pieces, lock an item ("Outfits with this") | Works. |
| Rate, save, rename, "I wore this today", build an outfit from scratch | Works. |
| Missing pieces → shopping list, linked back to the outfit and event date | Works. |
| Shopping list: generic needs or specific products, priority, budget, size, needed-by, bought → add to wardrobe | Works. |
| Nearby search: shopping-centre mode or radius, results by store with level/shop, availability, "goes with N things you own", "similar to yours", "on your list" | Works on **demo store data only**. |
| Phone layout (bottom bar) and desktop layout (side rail, two-column outfit builder) | Works. |

## Not built yet

- Google / Microsoft sign-in and Drive / OneDrive sync (local storage is in place and designed to be mirrored).
- Photo auto-tagging and background removal (`AiProvider.tagItem` is the hook).
- Automatic weather forecast for the date and location.
- Device location, mall detection and real store/product feeds (`StoreDirectory` is the hook).
- Body profile photos and "see it on me" preview.
- Trend intelligence, multiple profiles (kids), notifications.

## Sign-in setup (when ready)

1. **Google**: in Google Cloud Console create a project, enable the Google Drive API, set up the OAuth consent screen, and create OAuth client IDs for Web, Android and iOS. Scope needed: `https://www.googleapis.com/auth/drive.appdata`.
2. **Microsoft**: in Microsoft Entra admin centre → App registrations, register an app for "personal Microsoft accounts", add redirect URIs for web and mobile, and add the delegated permission `Files.ReadWrite.AppFolder`.
3. Pass the client IDs at build time (they are public identifiers, not secrets):

```bash
flutter run --dart-define=GOOGLE_CLIENT_ID=xxx --dart-define=MS_CLIENT_ID=yyy
```

## Code layout

```
lib/
  main.dart, app.dart        start-up, router, phone/desktop navigation
  models/                    wardrobe item, outfit, outfit context, shopping item
  data/                      local storage (Hive: files on mobile, IndexedDB on web), repositories
  services/
    request_parser.dart      plain language → outfit context
    recommender.dart         outfit suggestions, alternatives, missing pieces
    ai/                      AiProvider interface (any model provider can plug in)
    auth/                    sign-in state
    shop/                    store directory interface + demo data, wardrobe matching
  features/                  screens: auth, today, wardrobe, create, outfits, shop, settings
  widgets/                   shared widgets, outfit card
test/                        parser, recommender, models/shop, app flow
```
