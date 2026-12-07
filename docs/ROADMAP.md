# Chirp Journal roadmap

Last updated: 2026-12-07

This is the list of what still needs to be built, in order. Each phase builds on
the one before it, so finish a phase before starting the next unless a task says
it can run in parallel.

- [Decisions already made](#decisions-already-made)
- [Phase 0: stabilize (done)](#phase-0-stabilize-done)
- [Phase 1: foundations](#phase-1-foundations)
- [Phase 2: sync, self-hosted server, open source](#phase-2-sync-self-hosted-server-open-source)
- [Phase 3: moods, look and feel, habits](#phase-3-moods-look-and-feel-habits)
- [Phase 4: capture anywhere](#phase-4-capture-anywhere)
- [Phase 5: the vault](#phase-5-the-vault)
- [Phase 6: local AI and Nib](#phase-6-local-ai-and-nib)
- [Open questions](#open-questions)

---

## Decisions already made

| Topic | Decision |
|---|---|
| Name | Rename everything that can be renamed to **Chirp Journal**. Magpie stays as the brand and Nib's species. |
| Platforms | **Android and iOS only** for now. Windows, macOS, Linux and web were removed on 2026-12-07; add them back later with `flutter create --platforms=<name> .`. There is no Apple developer account, so iOS can only be tested in the simulator. |
| Google Drive | Live sync between devices, stored in the hidden `appDataFolder`. iCloud comes later. |
| Self-hosted server | A separate project, written in **Dart**, shipped as a Docker image. One instance can serve one user or many. Data is end-to-end encrypted; other services can read it only with an API key the user grants. **No Firebase** when self-hosting. |
| Licensing | Choose licenses that fit each part (see Phase 2). |
| Repository | When Phase 1 is finished, create a new GitHub repo and rename the old one (`MAgPIE-The-Brand/chirp-Journal`). |
| Local AI | Model download no larger than **1.2 GB**. Turned off on devices that can't run it. The self-hosted server can act as the fallback. The user can switch AI off entirely. |
| Vault | Two levels. Level 1 hides nothing. Level 2 hides and encrypts the entries the user picks, and even the server API needs a special scope to read them. Unlock with biometrics, PIN or TOTP. Once unlocked, hidden entries show up in the list, search and AI. |
| Illustrations | Original background illustrations, designed for this app. |
| Rant mode | The user will describe it before work starts. Ask first. |
| People personas | Always ask the user before creating a persona for someone mentioned in an entry. |

---

## Phase 0: stabilize (done)

Merged to `main` on 2026-12-07.

- Fixed the launch crash `type 'Null' is not a subtype of type 'List<dynamic>'` in `AppDataAdapter.read`. Settings saved by older versions lacked fields 14–17. All `AppData` fields and `JournalModel.favorite` now have defaults, and an unreadable settings box is reset instead of crashing every launch. Covered by `test/hive_migration_test.dart`.
- Rewrote ZIP import (Chirp and Day One) in `lib/services/journal_import.dart`: streams from disk, blocks zip-slip paths, tolerates missing or whole-number fields, never empties the journal first, keeps the local copy of an entry that exists on both sides, and skips thumbnails. Covered by `test/journal_import_test.dart`.
- Startup waits for the journal to open before showing the home screen. Controllers are no longer reused across sign-out and sign-in.
- Backup and restore flags reset on launch. Drive restore fetches every file (paginated), restores media before entries, and streams uploads and downloads.
- Calendar opens immediately and caches thumbnails.
- One 512 px JPEG thumbnail per photo, made in the background at most two at a time. The home list builds lazily by month.
- CI (`.github/workflows/ci.yml`) runs analyze, tests and a generated-code check on every PR. The Play Store workflow runs tests first and gives each build a unique version code.

Still to check on a real phone: a launch on an install that used to crash, a Chirp ZIP import, a Drive restore, and fast scrolling.

---

## Phase 1: foundations

Goal: the data model and settings everything else needs, plus the quick wins.

### 1.1 Data model migration (done, not yet tested on a phone)

Fields 13–19 added. Records from before the migration get `updatedAt` from
`timestamp` (or the epoch). A deleted entry becomes a tombstone that keeps only
its id and dates; its text, media, labels and place are removed. Drive backups
include tombstones, but ZIP export doesn't. Restore and import skip any id
already in the box, tombstones included. Tombstones are purged after 60 days
when the journal opens. The "once every device has synced" check comes with
the sync engine in Phase 2.

Add one batch of Hive fields to `JournalModel`, starting at field 13. Never reuse a number.

| Field | Type | Used by |
|---|---|---|
| `updatedAt` | `DateTime` | sync conflict resolution |
| `deletedAt` | `DateTime?` | deletion tombstones, so deleted entries don't come back after sync or restore |
| `mood` | `int?` | moods, backgrounds, analytics |
| `pinned` | `bool` (default `false`) | pinned entries |
| `backgroundId` | `String?` | per-entry background |
| `promptId` | `String?` | prompted journals |
| `privacyLevel` | `int` (default `0`) | the vault |

- Give every new field a `defaultValue` and extend `test/hive_migration_test.dart` with a record written by the current version.
- Set `updatedAt` on every save. Deleting an entry sets `deletedAt` instead of removing it; lists, calendar, media and export ignore tombstoned entries. Purge tombstones older than 60 days once every device has synced.

### 1.2 Drive reliability (done, not yet tested on a phone)

All Drive calls go through `lib/services/drive_client.dart`. Interrupted
uploads resume from the byte Drive reports. A backup reports which media
failed and keeps them queued for the next backup. Restored media is no longer
queued for upload again.

- **Retry Drive downloads** with exponential backoff and jitter (for example 1 s, 2 s, 4 s, 8 s, 5 attempts) on socket errors, timeouts, HTTP 429 and 5xx. Don't retry 4xx other than 429. Refresh the access token once on 401.
- Download to a `.partial` file and rename on success, so a failed download never leaves a half-written file where the real one belongs.
- Check the downloaded size (and `md5Checksum` when Drive returns one) before accepting the file.
- Apply the same retry policy to uploads.
- Show which files failed after a restore instead of a single generic error.

### 1.3 Search (done, not yet tested on a phone)

Index and matching live in `lib/services/search_index.dart`. Results and
filter chips are in `lib/widgets/search_results.dart`. The mood filter will be
added in Phase 3.

The current search only filters by favorite, label and place.

- Full-text search over entry text (Quill delta flattened to plain text), labels and address.
- Filters: date range, has photo/video/audio, favorite, pinned, mood (after Phase 3).
- Keep a small in-memory index rebuilt in an isolate when the journal changes, so typing stays smooth on large journals.
- Highlight the match in the results.
- AI search ("day at the beach") is in [Phase 6](#64-smart-search).

### 1.4 Notifications (done, not yet tested on a phone)

Planning is in `lib/services/notification_planner.dart` and scheduling is in
`lib/services/notifications.dart`. Notifications are planned 14 days ahead,
which stays under iOS's limit of 64 pending notifications, and re-planned
whenever the app opens or resumes and two seconds after the journal changes.
Re-planning also picks up time-zone changes. The plugin's boot receiver keeps
them across reboots. Tapping a reminder opens a new entry; tapping On This Day
opens the most recent entry written on that date. If the user doesn't open the
app for 14 days, reminders stop until they do.

One notification service on `flutter_local_notifications`, with a settings screen where each type has its own switch.

- **Daily reminder** at a time the user picks. Skip it if the user already wrote today.
- **On This Day**: entries from the same date in past years. Skip days with none.
- **Streak alert**: in the evening if today's entry is missing and the streak is at least 2 days.
- Request permission on first enable (Android 13+ and iOS). Reschedule after reboot and time-zone changes.

### 1.5 Theme (done, not yet tested on a phone)

Settings → Appearance (it wasn't linked from anywhere before) offers System,
Light or Dark, "Use your phone's colors", the three presets, and a custom
color picker (swatches plus a hue slider). `AppData` fields 18–20 store the
choices. The old `isDarkMode` field was never applied and is now unused.

- Follow the phone's colors (Material You `dynamic_color` on Android 12+), with the existing presets as fallback.
- A custom seed color picker. Light, dark or follow system.

### 1.6 Pinned entries (done, not yet tested on a phone)

Pinned entries also stay in their month, so the timeline has no gaps. The
vertical Pinned list was replaced by the Pinned row in 1.10.

- Pin or unpin from the entry menu. Pinned entries sit in a section at the top of Home.

### 1.7 Rename to Chirp Journal (done)

Most of this was already done. The app name on Android and iOS, the splash
image, export file names and in-app text all said Chirp Journal. What was left:
the old Firebase notification channel's visible name, and one release note.
Store listing text to paste into Play Console is in `docs/store-listing.md`.
In-app links to the website now point to `chirp.magpiethebrand.com` (they used to point to `magpie-journal.web.app`), with the same paths.

- App name on Android and iOS, splash, store listing text, notification channel names, export file names and in-app text.
- Leave the Android package id `com.magpiethebrand.journal` unchanged, because changing it creates a new Play Store app.
- The Firebase project id stays unchanged.

### 1.8 iOS (done)

The debug build runs in the iPhone 17 simulator (iOS 26.4) and opens on the
Welcome screen. What it took:

- iOS 15.0 minimum for the app and every pod. Xcode 27 refuses any target
  below 15.
- Simulator builds are arm64 only (`ios/Flutter/*.xcconfig` and `ios/Podfile`).
  Xcode 27's `lipo` rejects the two-architecture check that Flutter 3.41 runs.
  Remove this once Flutter fixes the check.
- Google Maps (and its API key) was removed on 2026-12-07; the map in Phase 3
  will use an open-source map instead.
- The first `pod install` takes about 30 minutes, because it downloads all of
  Firebase's source. Later runs reuse the cache.

Not tested yet: signing in, writing an entry, and each plugin past the
Welcome screen. Sign-in needs a Firebase account.

Needs an Apple developer account ($99 a year):
- Installing on a real iPhone for longer than 7 days (a free Apple ID allows
  7-day installs)
- Push notifications through APNs. Firebase Cloud Messaging is off in the
  app anyway. Scheduled local notifications work without an account.
- iCloud (planned as a sync option)
- TestFlight and the App Store
- Sign in with Apple, if it's added

- Get the iOS build compiling and running in the simulator with every plugin.
- Note what can't be done without a developer account: installing on a device, push notifications, iCloud and TestFlight.

### 1.9 Clean-up (done, not yet tested on a phone)

`flutter analyze` reports no issues, and CI now fails on any warning or info.
Long-pressing the app icon shows four shortcuts: New entry, Take a photo, Add
a video and Record a voice note. The media shortcuts capture first, so
cancelling creates no entry. The shortcuts have no icons yet; those come with
the Phase 4 widgets.

- Fix the analyzer warnings so CI can switch to fatal warnings.
- Wire up the quick actions that `main.dart` already registers (their handlers do nothing yet). Full widgets come in Phase 4.

### 1.10 Home: On This Day and pinned rows (done, not yet tested on a phone)

The widgets are in `lib/screens/home/home_rows.dart`. The rules (the On This
Day query, the pin limit, the "1 year ago" labels) are in
`lib/services/home_rows.dart` and shared with the notification. The cards
haven't been looked at on a screen yet, because Home needs a signed-in
account.

One horizontal row at the top of Home, above the month timeline, to save
vertical space: On This Day cards first, then pinned cards, with a thin
divider between the two groups. Pinned cards show a pin in the corner. An
entry that is both shows once, in its On This Day spot. The header is the On
This Day header, or "Pinned" when there's nothing on this date. Today the pinned section in
`lib/screens/home/home.dart` is a vertical list.

- **Card**: tall with rounded corners. If the entry has a photo, the first photo fills the card under a dark scrim. If not, the card uses a solid color from the theme (the mood color after Phase 3). The first few lines of text sit at the top in white, cut off with an ellipsis. A label at the bottom left shows when it was written ("1 year ago"). Tapping the card opens the entry.
- **Row**: scrolls sideways. The next card peeks in from the right edge so it's clear there is more.
- **On This Day**: a header with the title, a chip with today's date ("Jun 11") and a "See more" link. Cards show entries written on this date in past years, newest first. "See more" opens a list of every entry on this date. Leave these cards out when there are none. Uses the same query as the On This Day notification (1.4).
- **Pinned**: at most 5 pinned entries. Pinning a sixth shows a message asking the user to unpin one first. A journal that already has more than 5 keeps them, but can't pin more until it's under 5. Leave these cards out when nothing is pinned; the row hides when both are empty. Pinned entries also stay in their month (1.6).

**Done when:** the migration is shipped, the three notification types work with toggles, theme follows system colors, entries can be pinned (up to 5) and show in the pinned row, On This Day shows at the top of Home, search finds text, and the iOS simulator build runs. Then create the new GitHub repo.

---

## Phase 2: sync, self-hosted server, open source

### 2.1 Sync engine

- A `SyncBackend` interface (list changes since a cursor, push changes, upload and download media) so Drive, the self-hosted server and later iCloud share one engine.
- Last-writer-wins per entry using `updatedAt`, tombstones for deletes, and media stored by content hash so the same photo is never uploaded twice.
- Sync on app start, after each save (debounced) and periodically in the background.
- Show sync status and the last sync time in settings.

### 2.2 Drive sync v2

- Replace "one big JSON plus media" backups with one small file per entry plus media in `appDataFolder`, so two phones can sync without overwriting each other.
- Migrate existing Drive backups the first time v2 runs.

### 2.3 Self-hosted server (new repository)

- Dart (`shelf` or `dart_frog`), PostgreSQL or SQLite, Docker image and `docker-compose.yml`.
- Single-user and multi-user modes.
- Its own accounts and auth (no Firebase), so the app needs a "Use my own server" sign-in path that skips Firebase entirely.
- End-to-end encryption: the app encrypts entries and media with a key the server never sees.
- API keys with scopes, for example read entries, read moods, write entries. A key gets a wrapped copy of the data key so it can decrypt only what its scope allows. Level 2 vault entries need a separate scope.
- OpenAPI spec plus written docs for third-party developers.
- Optional: host the AI fallback model (Phase 6).

### 2.4 Open source

- Licenses: AGPL-3.0 for the server, so hosted copies must share changes. The app is GPL-3.0-or-later with an app-store permission (decided 2026-12-07, see `LICENSE` and `NOTICE.md`). Nib's art and the illustrations under CC BY-NC-SA 4.0 or kept proprietary.
- Move Firebase config files out of the repo and supply them through CI secrets. Add example files with placeholders.
- Scan the whole git history for secrets (`gitleaks`). Rotate anything found before the repo goes public.
- Add `CONTRIBUTING.md`, a code of conduct, issue templates and a short architecture guide.

---

## Phase 3: moods, look and feel, habits

- **Moods**: pick a mood when writing. Analytics screen with a mood calendar, weekly and monthly trends, and correlations with labels and places.
- **Backgrounds**: a set of original doodle-style illustrations (like a chat wallpaper) tinted by the entry's mood. Choose a background per entry or for the whole journal.
- **Prompts**: a library of writing prompts. Start an entry from a prompt and record which prompt was used.
- **Rant mode** ("spilling the tea"): ask the user to specify it before starting.
- **PDF**: share one entry as a PDF and export a date range or the whole journal as one PDF, with photos. `lib/services/pdf_create.dart` is the starting point.
- **Map**: a full-screen map of every entry that has a location. `lib/screens/map/map.dart` is a placeholder today.
  - Do this first: right now only imported entries have coordinates, because the editor never saves a location and the app has no location package. Add `geolocator` (plus `geocoding` to fill `address`). Save the current location when a new entry is created, behind a setting that is off until the user allows location access. Let the user change or remove an entry's place from the editor.
  - Open it from a new "Map" item in the side nav (`lib/widgets/drawers_widget.dart`).
  - Use an open-source map, not Google Maps (the app has no Maps API key any more): for example `flutter_map` with OpenStreetMap-based tiles from a provider whose terms allow app use, or MapLibre. Decide before starting. Show the user's location as the usual blue dot when location permission is granted. Open centered on the user, or fit all pins on screen if permission is denied.
  - One pin per entry, placed at its `latitude` and `longitude`, in the theme's accent color.
  - Pins that are close together merge into one stack as the user zooms out and split apart again as they zoom in. A stack of more than one entry shows the number of entries on the pin. A single entry shows no number.
  - Tapping a single pin opens the entry. Tapping a stack opens a bottom sheet listing its entries, newest first.
  - Use the map package's clustering plugin if it has one (for example `flutter_map_marker_cluster`). If its cluster icons can't be styled to match, group the pins in Dart and draw the count onto the marker.
  - If no entries have a location, show an empty state explaining how to turn on saving locations.
- **Streaks and badges**: badges for milestones. A full-screen streak dialog when a streak is about to end and when it is restored. Streak notifications are part of Phase 1.4.

---

## Phase 4: capture anywhere

- **App shortcuts and home-screen widgets**: new entry, take photo, record video, record voice, and record today's one-second clip.
- **One second a day**: record or pick one second of video per day and stitch them into a movie. `ffmpeg_kit` is retired, so use native APIs (Media3 Transformer on Android, AVFoundation on iOS) through a small platform channel.
- **Local speech-to-text**: dictate entries on the device, with no audio leaving the phone. Use the platform recognizer in offline mode first. Consider a small Whisper model only if quality is not good enough.

---

## Phase 5: the vault

- Level 1: no hiding (current behaviour).
- Level 2: the user picks entries to hide. They are encrypted on the device with a vault key, and their media is encrypted too.
- Unlock with biometrics, PIN or TOTP. Lock again after a timeout or when the app goes to the background.
- After unlocking, hidden entries appear in the list, search and AI. Before unlocking, they don't exist anywhere in the UI, notifications or widgets.
- Sync stays end-to-end encrypted, and the server API needs the special vault scope to read hidden entries.
- PIN or TOTP recovery that doesn't let anyone bypass the vault. Explain clearly to the user that a lost vault key means lost entries.

---

## Phase 6: local AI and Nib

Everything here runs on the device when the phone can handle it, falls back to the user's own server if they have one, and can be switched off.

### 6.1 Model

- Pick a small instruction-tuned model that fits in 1.2 GB once quantized, running through llama.cpp or MediaPipe LLM.
- Detect capable devices (RAM, chip) and download the model only after the user opts in.

### 6.2 Buddy

- Ask questions about past entries ("When did I last see Sam?"). Answers cite the entries they came from.
- Retrieval: on-device text embeddings for every entry, stored locally and updated on save.

### 6.3 Personas

- Detect people mentioned in entries and **ask before** creating a persona for each.
- A persona collects what the journal says about that person. The user can edit or delete it at any time.

### 6.4 Smart search

Find entries by meaning, not just exact words. Searching "day at the beach" should find:

- entries whose text talks about the beach, even with other words ("swam in the sea", "sand everywhere"), using the text embeddings from 6.2;
- entries with photos of a beach, using on-device image labels (for example ML Kit image labeling) computed in the background and stored with each photo;
- entries whose saved place is a beach.

Rank the combined results and show why each one matched (text, photo or place). Works offline, and includes vault entries only while the vault is unlocked. Image labeling is small and doesn't need the LLM, so it can start in Phase 3 or 4 to have the index ready.

### 6.5 Personality, mood and gratitude

- Adapt the AI's tone to the user's writing style and current mood.
- Gratitude notifications that remind the user of good moments from past entries (toggle in notification settings).

### 6.6 Nib

- Talk to Nib by voice or text. Nib reacts with the mascot animations, and at the end saves a summary of the conversation as an entry.
- Use Nib elsewhere: empty states, streak dialogs, prompts and onboarding.

---

## Open questions

1. **Rant mode**: what it should look and feel like (asked before Phase 3 work starts).
2. **Nib and illustration art license**: open (CC BY-NC-SA) or kept proprietary?
