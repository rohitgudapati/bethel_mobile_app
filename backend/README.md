# Bethel Prayer House – Firebase backend

Everything the app needs runs on Firebase (Google Cloud):

| Piece | What it does |
|---|---|
| **Firestore** | Church content: song books and songs, events, services, ministries, verses, prayer wall, sermon comments |
| **Firebase Auth** | Email/password, phone (texted code), Google and guest (anonymous) sign-in |
| **Cloud Functions** | `syncYouTube` every 10 minutes, `syncYouTubeSunday` every 2 minutes on Sunday afternoons, `syncYouTubeFull` nightly, `syncYouTubeNow` for admins, and counters for "I prayed" and verse likes |
| **Secret Manager** | The YouTube Data API key |
| **Storage** | Church images, song recordings and book PDFs (under `public/`) |

## What the YouTube sync does

| On YouTube | In the app |
|---|---|
| A live stream that is on air (Sunday service or a special event) | **LIVE** banner on Home and Watch, plays inside the app. Only while streaming; checked every 2 minutes on Sunday afternoons and every 10 minutes otherwise |
| A scheduled stream | "UPCOMING · Starts Sun, Nov 29 · 3:00 PM" banner (no LIVE label) |
| Nothing live or scheduled | "NEXT SERVICE" banner for the coming Sunday at 3:00 PM |
| A finished live stream or a normal upload | **Sermon** |
| A video in a playlist | Sermon in that **series** (e.g. "Romans Series") |
| A video in a playlist whose name contains "Testimon" | **Testimony** |
| A video in a playlist whose name contains "Interview" | **Interview** |
| A video up to 60 seconds, or up to 3 minutes with #shorts | **Short** |
| A video made private or deleted | Removed from the app |

Admins can hide a video or change its type or preacher in Firestore (`hidden`,
`typeOverride`, `preacher`, `seriesOverride`); the sync never overwrites those fields.
With five playlists it uses about 1,500 of the 10,000 free YouTube API units per day (about 2,600 on Sundays).

## Set up the live project (one time)

You need a Google account. Steps 1–3 happen in the browser.

1. **Create the Firebase project.** Go to <https://console.firebase.google.com>, choose
   *Create a project*, and name it (for example `bethel-prayer-house`). Note the project ID.
2. **Switch to the Blaze plan** (*Upgrade* in the console). Cloud Functions, scheduled jobs
   and Secret Manager need it. A church this size normally stays inside the free allowance;
   set a budget alert (e.g. $10/month) under *Usage and billing*.
3. **Turn on what the app uses:**
   - *Build → Authentication → Sign-in method*: enable **Email/Password**, **Phone**, **Google** and **Anonymous**. For Phone, add test numbers under *Phone numbers for testing* while developing; real texts are billed after the free tier.
   - *Build → Firestore Database*: create the database (production mode, region `us-central1`).
   - *Build → Storage*: get started (same region).
   - In the Google Cloud console for the same project, open
     <https://console.cloud.google.com/apis/library/youtube.googleapis.com>, click **Enable**,
     then *APIs & Services → Credentials → Create credentials → API key*. Restrict the key to
     **YouTube Data API v3**.
4. **Deploy from a computer** with Node.js 22 installed:

   ```bash
   npm install -g firebase-tools
   firebase login
   cd backend
   firebase use --add            # pick the project, alias "default"
   cd functions && npm install && cd ..
   firebase functions:secrets:set YOUTUBE_API_KEY   # paste the API key
   firebase deploy               # YOUTUBE_CHANNEL defaults to @bethelprayerhousenaperville
   ```

5. **Load the starting content** (song books, services, ministries, elders, events, verses),
   including the full Songs of Zion and Bethel English Songs books from `assets/songs/`
   (kept out of git; see `assets/songs/README.md`):

   ```bash
   gcloud auth application-default login
   cd backend/functions
   GOOGLE_CLOUD_PROJECT=<project-id> npm run seed -- --production \
     --book songs-of-zion=../../assets/songs/songs_of_zion.json \
     --book bethel-english=../../assets/songs/bethel_english.json
   ```

6. **Make yourself an admin** after signing in to the app once:

   ```bash
   GOOGLE_CLOUD_PROJECT=<project-id> npm run make-admin -- you@example.com
   ```

7. **Connect the app:**

   ```bash
   dart pub global activate flutterfire_cli
   flutterfire configure --project=<project-id>   # writes lib/firebase_options.dart
   flutter run --dart-define=BACKEND=firebase
   ```

The first sync runs within 10 minutes of deploying. Check *Functions → Logs* for
"YouTube sync finished".

## Develop locally with the emulators

No Google account needed. From `backend/functions`:

```bash
npm install
npm test                    # unit tests for the YouTube rules
npm run test:emulator       # sync, seed, triggers and security rules against the emulators
```

Run the app against local data:

```bash
cd backend && npx --prefix functions firebase emulators:start --only firestore,auth --project demo-bethel
# in another terminal
cd backend/functions && FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 npm run seed
cd ../.. && flutter run --dart-define=BACKEND=firebase --dart-define=USE_FIREBASE_EMULATOR=true
```

On an Android emulator add `--dart-define=EMULATOR_HOST=10.0.2.2`.

While the emulators run, the admin console at <http://127.0.0.1:4000> shows the data, sign-ins and logs, like the Firebase console.

## Data model

| Collection | Fields |
|---|---|
| `church/info` | name, address, country, phone, email |
| `church/live` | status (`live`/`upcoming`/`none`), videoId, title, thumbnail, scheduledStart, viewers |
| `church/youtube` | channelId, channelTitle, lastSync, series |
| `videos/{youtubeId}` | kind, type, title, description, thumbnail, publishedAt, durationSec, series, hidden, removed, typeOverride, preacher, seriesOverride |
| `videos/{id}/comments` | uid, name, text, createdAt |
| `songBooks/{id}` | title, language, image, order, songCount, topics (optional list of {en, te, from, to, icon}: the sections of the book by song number) |
| `albums/{id}` | title, subtitle, image, startDate, endDate, dates (optional text, e.g. "Dec 4–6, 2027"), addedOn, songIds (song document ids in singing order), hidden, isNew (optional; otherwise new until a week after endDate) |
| `playlists/{youtubeId}` | title, thumbnail, itemCount, position, kind, removed, hidden (written by the YouTube sync) |
| `songs/{bookId}-{number}` | bookId, number, title, artist, lyricist, lyrics {language: text}, chordKey, chords, audioUrl, trendingScore |
| `events/{id}` | title, date, time, venue, description, image, speakers, category |
| `events/{id}/rsvps/{uid}` | one per person |
| `services/{id}` | name, schedule, description, image, icon, order |
| `serviceRequests/{id}` | uid, serviceId, name, phone, note, createdAt (admins only) |
| `ministries/{id}` | name, info, image, meets, order |
| `verses/{id}` | date, text, reference, image, likes, shares, views |
| `prayerRequests/{id}` | uid, name, request, category, public, createdAt, prayedCount |
| `prayerContacts/{id}` | uid, email, phone (admins only) |
| `books`, `pictures`, `readingPlan` | as in `seed/content.json` |
| `users/{uid}` | name, email, saved songs (owner only) |

Security rules are in `firestore.rules` and covered by `functions/test/rules.emulator.test.ts`.

## Giving (Stripe)

Functions in `functions/src/givingFunctions.ts`: `createGift`, `stripeWebhook`, `chargeMonthlyGifts`, `manageMonthlyGift`.
Card details never reach the app's code or Firebase; Stripe's payment sheet sends them to Stripe.
Monthly gifts are charged by `chargeMonthlyGifts` on the same day each month (no Stripe Billing fee).

Setup (test mode first, then live):
1. Stripe dashboard → Developers → API keys. Put the **secret key** in Firebase (never in code or chat):
   `firebase functions:secrets:set STRIPE_SECRET_KEY`
2. Deploy: `firebase deploy --only functions,firestore:rules`
3. Stripe dashboard → Developers → Webhooks → Add endpoint:
   `https://us-central1-bethel-prayer-house-eb47e.cloudfunctions.net/stripeWebhook`,
   events `payment_intent.succeeded` and `payment_intent.payment_failed`. Copy its signing secret:
   `firebase functions:secrets:set STRIPE_WEBHOOK_SECRET`, then deploy again.
4. Build the app with the **publishable key**: `--dart-define=STRIPE_PUBLISHABLE_KEY=pk_test_…`
   (and `--dart-define=APPLE_MERCHANT_ID=merchant.…` once Apple Pay is set up).
5. Stripe dashboard → Settings → Customer emails → turn on **Successful payments** (receipts).

Without a publishable key (demo, web preview) the app shows a stand-in payment sheet and takes no money.

## Event banners (Special Meetings, Christmas, New Year)

Admins add them in the app: **More › Admin › Add a banner** (only for accounts with the `admin`
claim: `npm run make-admin -- someone@example.com`). The image goes to Storage `banners/`, the
event to `events/{id}`:

| Field | Example |
|---|---|
| `title` | Special Meetings 2026 |
| `date`, `endDate` | Dec 5, Dec 8 (timestamps) |
| `showFrom` | Nov 21: the banner shows on Home from this day (default two weeks before) |
| `banner`, `image` | Storage download URL |
| `speakerTitle`, `speakers` | Man of God, [Bro. David Aravindam] |
| `theme` | One thing I have desired of the Lord |
| `sessions` | [{title: Session 1, start: Dec 5 7:00 PM}, …] |
| `albumId` | id of the song book in `albums/` ("Songs for these meetings") |
| `notify` | true: push when it appears and the evening before |

Home shows it under the verse before the event, at the top on its days (the live card while
YouTube is live), and drops it after the last day by itself.

## Push notifications

- Topics: `live` ("We're live", any hour), `events`, `announcements`. Prayer updates go to the
  member's phones (`pushTokens/{uid}`) at 1, 3, 5, 10, 25… prayers.
- An announcement: add `announcements/{id}` with `title`, `body` (admins only).
- Quiet hours 9 PM–7 AM Central: everything but "We're live" waits until 7 AM.
- iPhone: upload an APNs key (Apple Developer › Keys) in Firebase › Project settings › Cloud
  Messaging, and in Xcode turn on Push Notifications and Background Modes › Remote notifications.
- Deploy: `firebase deploy --only functions,firestore:rules,storage`.

## Church admin (run the church from the app)

Admins open **More › Admin › Church admin**. Everything there writes to Firestore with a
history line (`adminLog`), and deletes go to Recently deleted (`deleted`, kept 30 days):

| Area | Firestore |
|---|---|
| Banners and events | `events` |
| Song books, songs, albums | `songBooks`, `songs` (`<bookId>-<number>`), `albums` |
| Services | `services` (the app writes `schedule` from day/time pickers) |
| Verse of the day | `verses/day-YYYY-MM-DD` {date, reference} |
| Trivia | `questionBank` (fix, retire, add); insights from `triviaInsights` |
| Prayer wall | `prayerRequests` (`held`, `hidden`, `needsReview`); `church/info.prayerApproval` |
| Announcements | `announcements` (now, or `sendAt` + `status: scheduled`) |
| Admins | callables `listAdmins`, `setAdmin` (email or phone) |
| Church details | `church/info` (address, links, Give funds, Sunday time, elders intro) |
| Ministries, elders, books | `ministries`, `elders`, `books` |
| Photo gallery | `galleryAlbums` {title, date, cover, eventId, photoCount, auto}, `galleryPhotos` {albumId, url, thumb, order} |

After deploying this version once:

1. `firebase deploy --only functions,firestore:rules,firestore:indexes,storage`
2. `GOOGLE_CLOUD_PROJECT=bethel-prayer-house-eb47e npm run build-catalogs` (song book files, once)
3. From then on, nobody needs the code: admins change content in the app.

`npm run seed -- --production` now refuses once admins have edited content (it would overwrite
their work); pass `--force` only if you really mean to.
