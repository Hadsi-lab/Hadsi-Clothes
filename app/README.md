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
| Sign in with Google or Microsoft, or continue as a guest | Built; needs your OAuth client IDs (see below). Untested against real Google/Microsoft accounts until those exist. |
| Sync to the user's own Google Drive (hidden app folder) or OneDrive (app folder) | Built and unit-tested against simulated drives. Syncs on sign-in, app start, return to foreground, 4 s after any change, and on "Sync now". Works offline; catches up later. |
| Guest → account upgrade | Settings → Back up and sync uploads everything already on the device. |
| Sign out / delete | Sign-out syncs first, then removes that account's data from the device. "Delete all my data" also deletes it from Drive/OneDrive. |
| Wardrobe: add/edit/delete items, several photos each (camera or gallery), colours, pattern, formality, warmth, seasons, waterproof, activewear, brand, size, material, status | Works. Saved on the device and synced when signed in. |
| Fill in item details from photos (name, category, colours, pattern, formality, warmth, seasons, waterproof, activewear; brand, size and fabric when a label is visible) | Works through the Wearwise server ([`../worker`](../worker/README.md)). Photos are turned upright, stripped of location/camera details and shrunk to 1600 px on the device first. Runs automatically for new items; "Fill in from photos" for existing ones. Never overwrites what you've typed; Undo puts everything back. Needs a Google or Microsoft sign-in. |
| Plain-language outfit requests ("Picnic on Saturday afternoon, indoors, 20 degrees, no rain") turned into editable details | Works (rule-based parser). |
| Outfit suggestions from your wardrobe, with reasons | Works (rule-based recommender, learns from your star ratings). |
| Outfits from: **My wardrobe** (gaps filled with specific pieces to buy), **Mix in new** (your clothes plus a new piece or two), **All new** (complete looks to shop); "Add all to list" | Works. New pieces come from a built-in list of classic pieces, filtered by Menswear / Womenswear / Everything. |
| Add from a shop link: paste a product page, tick the colours you own and their sizes; each colour becomes an item with the shop's picture | Works through the Wearwise server: reads Uniqlo's product data, Shopify stores, schema.org product data, or (failing those) the page text with the AI model. Some shops block automated reading; then add the item yourself. |
| Your profile: face and full-body photos (with consent, 18+), height, weight, body shape (hourglass, pear, inverted triangle, rectangle, apple) | Works. Synced to your Drive/OneDrive with the wardrobe; "Stop using my photos" deletes the photos. Body shape nudges suggestions towards flattering colour placement and layers, with a short tip. |
| First run: welcome screen offers to set up your profile first, or later; a reminder stays on Today until it's done (or hidden) | Works. |
| Show on me: a large "See it on you" panel on every outfit (one tap makes the picture); 4 poses × 7 scenes; turn between front, ¾, side and back; swipe each piece through your own and new pieces, then save the outfit; tap a picture for full screen with pinch, scroll and double-tap zoom | Works through the Wearwise server (OpenAI image model). A quick draft first (about 15 s, 40 a day), then "Sharpen" remakes it at full quality (about 30 s, 10 a day). Other angles are matched to the front picture. Pictures are kept on the device (last 60), not synced. Weight and body shape are sent with your photos when set. |
| Swap a piece, try a piece in another colour, add or remove pieces, lock an item ("Outfits with this") | Works. |
| Rate, save, rename, "I wore this today", build an outfit from scratch | Works. |
| Missing pieces → shopping list, linked back to the outfit and event date | Works. |
| Shopping list: generic needs or specific products, priority, budget, size, needed-by, bought → add to wardrobe | Works. |
| Nearby search: shopping-centre mode or radius, results by store with level/shop, availability, "goes with N things you own", "similar to yours", "on your list" | Works on **demo store data only**. |
| Phone layout (bottom bar) and desktop layout (side rail, two-column outfit builder) | Works. |

## Not built yet

- Background removal from item photos.
- Automatic weather forecast for the date and location.
- Device location, mall detection and real store/product feeds (`StoreDirectory` is the hook).
- Trend intelligence, multiple profiles (kids), notifications.

## Server setup

Photo tagging, Show on me and staying signed in to Google on the web use the Wearwise server ([`../worker/README.md`](../worker/README.md)), which also hosts the web app.

- **Web**: uses the server at its own address. Nothing to set.
- **Phones**: build with `--dart-define=WEARWISE_API_URL=https://wearwise.<your-subdomain>.workers.dev`.
- **No server** (e.g. a static preview): `--dart-define=WEARWISE_API_URL=none`. "Fill in from photos" and Show on me are hidden and nothing leaves the device.

## Sign-in setup

Client IDs are public identifiers, not secrets. Pass them at build time:

```bash
flutter run -d chrome --web-port 5000 \
  --dart-define=GOOGLE_WEB_CLIENT_ID=xxx.apps.googleusercontent.com \
  --dart-define=GOOGLE_IOS_CLIENT_ID=yyy.apps.googleusercontent.com \
  --dart-define=MS_CLIENT_ID=00000000-0000-0000-0000-000000000000
```

Optional: `--dart-define=MS_TENANT=consumers` to allow personal Microsoft accounts only (default `common` allows personal and work/school).

### Google (Google Cloud Console)

1. Create a project and enable the **Google Drive API**.
2. **OAuth consent screen**: add the scopes `openid`, `email`, `profile` and `.../auth/drive.appdata`. Add yourself as a test user while the app is in testing.
3. **Credentials → Create OAuth client ID**:
   - **Web application**: add your site origins (e.g. `http://localhost:5000` and your production URL) under *Authorised JavaScript origins*. This ID is `GOOGLE_WEB_CLIENT_ID` and is also used by Android. Its *client secret* goes only on the server (`GOOGLE_CLIENT_SECRET`, see the server README), never in the app.
   - **Android**: package `au.wearwise.wearwise` plus the SHA-1 of your signing key (`cd android && ./gradlew signingReport`).
   - **iOS**: bundle ID `au.wearwise.wearwise`. This ID is `GOOGLE_IOS_CLIENT_ID`. Put its *iOS URL scheme* in `ios/Flutter/Wearwise.xcconfig`.

### Microsoft (Microsoft Entra admin centre → App registrations)

1. **New registration**: supported accounts "Personal Microsoft accounts and accounts in any organisational directory".
2. **Authentication → Add a platform**:
   - **Single-page application**: redirect URI `http://localhost:5000/auth.html` and your production `https://<your-site>/auth.html`.
   - **Mobile and desktop applications**: custom redirect URI `au.wearwise.app://auth`.
3. **API permissions** (Microsoft Graph, delegated): `User.Read`, `Files.ReadWrite.AppFolder`, `offline_access`, `openid`, `profile`, `email`.
4. The *Application (client) ID* is `MS_CLIENT_ID`. No client secret is used.

### Known limits

- **Google on the web**: browsers only get one-hour Google tokens, so the server keeps the user signed in (up to 180 days of inactivity). Google gives the long-lived access only the first time someone agrees; if a user had already agreed before the server was set up, they may see **Reconnect Google Drive** hourly until they remove Wearwise at myaccount.google.com/connections and sign in again. Without the server, the app falls back to hourly reconnects. Microsoft web sessions renew for 24 hours, then need a sign-in.
- **Two devices editing the same item at the same moment**: the later edit wins for that item. Different items never overwrite each other.
- **OneDrive**: single files over 4 MB are refused; photos are resized to 1600 px when added, so they stay well under that.

## How sync works

- The device copy is the working copy, so the app works offline.
- The cloud folder holds `wearwise-data.json` (wardrobe, outfits, shopping list) and one `photo-<id>.jpg` per photo. Google's folder is hidden from the user's Drive; OneDrive's is `Apps/<your app registration name>`.
- Each record carries an `updatedAt` time; when two copies differ, the newer one wins. Deletions are recorded so they reach every device.
- Sign-in state and sync status stay on the device and are never uploaded.

## Code layout

```
lib/
  main.dart, app.dart        start-up, router, phone/desktop navigation
  models/                    wardrobe item, outfit, outfit context, shopping item
  data/                      local storage (Hive: files on mobile, IndexedDB on web), repositories
  services/
    request_parser.dart      plain language → outfit context
    recommender.dart         outfit suggestions, alternatives, missing pieces
    ai/                      AiProvider interface; BackendAi calls the Wearwise API for photo tagging
    auth/                    Google and Microsoft sign-in, session restore
    sync/                    Drive/OneDrive clients, merge engine, background sync
    shop/                    store directory interface + demo data, wardrobe matching
  features/                  screens: auth, today, wardrobe, create, outfits, shop, settings
  widgets/                   shared widgets, outfit card
test/                        parser, recommender, models/shop, sync, auth, AI tagging, app flow
```
