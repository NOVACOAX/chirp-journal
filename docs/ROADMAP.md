# Chirp Journal roadmap

Last updated: 2026-12-13

This is the list of what still needs to be built, in order. Each phase builds on
the one before it, so finish a phase before starting the next unless a task says
it can run in parallel.

- [Decisions already made](#decisions-already-made)
- [Phase 0: stabilize (done)](#phase-0-stabilize-done)
- [Phase 1: foundations (done)](#phase-1-foundations-done)
- [Phase 2: sync, self-hosted server, open source (done)](#phase-2-sync-self-hosted-server-open-source-done)
- [Phase 3: moods, look and feel, habits](#phase-3-moods-look-and-feel-habits)
- [Phase 4: capture anywhere](#phase-4-capture-anywhere)
- [Phase 5: the vault (done)](#phase-5-the-vault-done)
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
| Vault | Built in Phase 5 (decided 2026-12-13): the vault hides and encrypts the entries the user picks, against people who pick up the phone, even ones who know its PIN or have a fingerprint on it. Unlock with the writer's own vault PIN, an optional fingerprint, or the recovery code; no TOTP. Once unlocked, vault entries show up in the lists and search (and AI in Phase 6) with a lock icon. |
| Illustrations | Original background illustrations, designed for this app. |
| Rant mode | Done in Phase 3.4: rant and tea entry kinds, let it go, private entries. |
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

Checked on an Android phone on 2026-12-08.

---

## Phase 1: foundations (done)

Goal: the data model and settings everything else needs, plus the quick wins.

### 1.1 Data model migration (done, tested on Android)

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
| `feelings` | `List<String>` (default `[]`), HiveField 20 | moods (added in 3.1) |

- Give every new field a `defaultValue` and extend `test/hive_migration_test.dart` with a record written by the current version.
- Set `updatedAt` on every save. Deleting an entry sets `deletedAt` instead of removing it; lists, calendar, media and export ignore tombstoned entries. Purge tombstones older than 60 days once every device has synced.

### 1.2 Drive reliability (done, tested on Android)

All Drive calls go through `lib/services/drive_client.dart`. Interrupted
uploads resume from the byte Drive reports. A backup reports which media
failed and keeps them queued for the next backup. Restored media is no longer
queued for upload again.

- **Retry Drive downloads** with exponential backoff and jitter (for example 1 s, 2 s, 4 s, 8 s, 5 attempts) on socket errors, timeouts, HTTP 429 and 5xx. Don't retry 4xx other than 429. Refresh the access token once on 401.
- Download to a `.partial` file and rename on success, so a failed download never leaves a half-written file where the real one belongs.
- Check the downloaded size (and `md5Checksum` when Drive returns one) before accepting the file.
- Apply the same retry policy to uploads.
- Show which files failed after a restore instead of a single generic error.

### 1.3 Search (done, tested on Android)

Index and matching live in `lib/services/search_index.dart`. Results and
filter chips are in `lib/widgets/search_results.dart`. The mood filter (score
and feelings) came with Phase 3.1.

The current search only filters by favorite, label and place.

- Full-text search over entry text (Quill delta flattened to plain text), labels and address.
- Filters: date range, has photo/video/audio, favorite, pinned, mood (added in 3.1).
- Keep a small in-memory index rebuilt in an isolate when the journal changes, so typing stays smooth on large journals.
- Highlight the match in the results.
- AI search ("day at the beach") is in [Phase 6](#64-smart-search).

### 1.4 Notifications (done, tested on Android)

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

### 1.5 Theme (done, tested on Android)

Settings → Appearance (it wasn't linked from anywhere before) offers System,
Light or Dark, "Use your phone's colors", the three presets, and a custom
color picker (swatches plus a hue slider). `AppData` fields 18–20 store the
choices. The old `isDarkMode` field was never applied and is now unused.
The next `AppData` field, 21 (`askMoodOnNewEntry`, default on), came with
moods (3.1).

- Follow the phone's colors (Material You `dynamic_color` on Android 12+), with the existing presets as fallback.
- A custom seed color picker. Light, dark or follow system.

### 1.6 Pinned entries (done, tested on Android)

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

### 1.9 Clean-up (done, tested on Android)

`flutter analyze` reports no issues, and CI now fails on any warning or info.
Long-pressing the app icon shows four shortcuts: New entry, Take a photo, Add
a video and Record a voice note. The media shortcuts capture first, so
cancelling creates no entry. The shortcuts have no icons yet; those come with
the Phase 4 widgets.

- Fix the analyzer warnings so CI can switch to fatal warnings.
- Wire up the quick actions that `main.dart` already registers (their handlers do nothing yet). Full widgets come in Phase 4.

### 1.10 Home: On This Day and pinned rows (done, tested on Android)

The widgets are in `lib/screens/home/home_rows.dart`. The rules (the On This
Day query, the pin limit, the "1 year ago" labels) are in
`lib/services/home_rows.dart` and shared with the notification.

One horizontal row at the top of Home, above the month timeline, to save
vertical space: On This Day cards first, then pinned cards, with a thin
divider between the two groups. Pinned cards show a pin in the corner. An
entry that is both shows once, in its On This Day spot. The header is the On
This Day header, or "Pinned" when there's nothing on this date. Today the pinned section in
`lib/screens/home/home.dart` is a vertical list.

- **Card**: tall with rounded corners. If the entry has a photo, the first photo fills the card under a dark scrim. If not, the card uses a solid color from the theme, or a soft tint of the entry's mood color when it has one (3.1). The first few lines of text sit at the top in white, cut off with an ellipsis. A label at the bottom left shows when it was written ("1 year ago"). Tapping the card opens the entry.
- **Row**: scrolls sideways. The next card peeks in from the right edge so it's clear there is more.
- **On This Day**: a header with the title, a chip with today's date ("Jun 11") and a "See more" link. Cards show entries written on this date in past years, newest first. "See more" opens a list of every entry on this date. Leave these cards out when there are none. Uses the same query as the On This Day notification (1.4).
- **Pinned**: at most 5 pinned entries. Pinning a sixth shows a message asking the user to unpin one first. A journal that already has more than 5 keeps them, but can't pin more until it's under 5. Leave these cards out when nothing is pinned; the row hides when both are empty. Pinned entries also stay in their month (1.6).

**Done when:** the migration is shipped, the three notification types work with toggles, theme follows system colors, entries can be pinned (up to 5) and show in the pinned row, On This Day shows at the top of Home, search finds text, and the iOS simulator build runs. Then create the new GitHub repo.

---

## Phase 2: sync, self-hosted server, open source (done)

Tested by hand on an Android phone on 2026-12-08: Drive sync, server sync,
sign-in and account linking. Not yet run on the iPhone simulator past the
Welcome screen. The items left below don't block Phase 3.

### 2.1 Sync engine (done, tested on Android)

`lib/services/sync/sync_engine.dart` merges the journal with any
`SyncBackend` (`sync_backend.dart`). Each entry travels as one record: the
entry plus the MD5 of each media file it lists. Last writer wins by
`updatedAt`; deletes travel as tombstones. A tombstone is removed everywhere
once it is 60 days old and every device seen in the last 90 days has synced
since the delete. Media is stored once per content hash; media no entry uses
is deleted from the backend after a week. An entry is never pushed before
its media, so other phones never see a photo that isn't there yet.

The journal can sync to Google Drive, the user's own server, or both. Each
target keeps its own cursor and sync marks (in a Hive box per user,
`sync_state_<uid>`); a change pulled from one is pushed to the other.
`SyncService` (`sync_service.dart`) runs while the app is open: when the
journal opens, on resume, 5 seconds after a change and every 15 minutes.
Settings → Sync shows status, last sync time and files that didn't
transfer. Background sync with the app closed is left for later: it needs
Google sign-in to work silently in the background, which can only be tested
on a phone.

Decided 2026-12-08: Drive data is not encrypted (the app folder is private
to the app; the vault in Phase 5 encrypts hidden entries).

### 2.2 Drive sync v2 (done, tested on Android)

`lib/services/sync/drive_sync_backend.dart`. In `appDataFolder`:
`entry-<id>.json` per entry, `media-<md5>` per media file and
`device-<id>.json` per phone. Each sync reads only Drive's change feed since
the last one. The old single-file backup (2.2.x and older) is merged on the
first sync: its JSON is read and its media renamed on Drive to `media-<md5>`
(Drive already knows each file's MD5), so nothing is downloaded or uploaded
again. Then the old files are removed. A phone still on 2.2.x that writes the
old backup again gets merged again, but its own restores no longer find
media. Replaces `backup_restore.dart` and `auto_backup.dart`; Google tokens
are no longer stored in `AppData`.

### 2.3 Self-hosted server (done, tested on Android)

Separate public repository, [`NOVACOAX/chirp-journal-server`](https://github.com/NOVACOAX/chirp-journal-server):
Dart, `shelf`, SQLite, a scratch Docker image (CI builds, smoke-tests and
publishes it to GHCR on tags), `docker-compose.yml` with Caddy for HTTPS, a
CasaOS app, `openapi.yaml`, AGPL-3.0. Single- or multi-user (`CHIRP_MODE`).
Rate-limited sign-in.

End-to-end encryption (`lib/services/sync/journal_crypto.dart`): the
password goes through PBKDF2-SHA256 (310,000 iterations) and HKDF into an
auth key (the only thing sent to the server) and an unlock key that wraps a
random journal key. Entries and media are AES-256-GCM (media in 1 MiB
chunks). Entry and media ids on the server are HMACs, so it doesn't learn
creation times or content hashes.

The server serves a web page at `/`: signed-in devices, password change,
API keys, and for admins (the first account) users and the sign-up policy.
API keys are `cjk_<id>.<auth>.<unlock>`, scoped, each with its own wrapped
copy of the journal key.

**Accounts** (`lib/services/account.dart`, `AccountService`). The app is
signed in with either a Chirp (Firebase) account or a server account; the
rest of the app only sees `uid`, which names the journal box.
- Login and Register link to "Use your own server instead": email and
  password only (Google sign-in is Firebase-only). The profile (name, photo,
  Drive switch) lives on the server, sealed with the journal key.
- Settings → Sync → Your server → "My Chirp account" copies the Chirp
  sign-in: the password is checked with Firebase, then the server account
  with the same email is signed in to or created. Firebase stays in charge:
  after a Firebase sign-in or password change, the app compares the password
  with the auth key it kept and re-keys the server if it changed (including
  a reset by email). Google-only accounts are asked to set a password first.
- The linked server's address and username are saved on the Firestore user
  doc (`server`), and the server profile records the Chirp uid (`chirpUid`).
  Signing in either way signs in to both: a Chirp email/password sign-in
  also signs in to the saved server; a "Use your own server" sign-in to a
  linked account also signs in to Chirp, which stays in charge. Google
  sign-ins get a "Reconnect" row in Sync settings, filled in. After signing
  out of a server account the phone remembers its address and email.
- Settings → Account → "Use only my server" (password accounts with a
  matching linked server): syncs, moves the profile to the server, deletes
  the Firebase account, and carries on with the same journal box.
- In server mode, feedback (Firestore) is unavailable and the email can't
  change.

Tested on Android on 2026-12-08: server sign-in, encrypted sync, linking
to a Chirp account and "Use only my server". Not yet run on the iPhone.

Still to do:
- PBKDF2 at 310,000 iterations takes about 5 s on a mid-range Android
  phone (1 s on a Mac), because it runs in Dart on a background isolate
  where plugins aren't available. cryptography_flutter's native PBKDF2
  would be far faster on Android's main isolate: switch once the non-ASCII
  vector in `test/journal_crypto_test.dart` passes on an Android phone
  (Java must encode passwords as UTF-8 like Dart).
- Done: a linked server that signed the phone out after the Chirp password
  changed is re-keyed with the auth key the phone kept (on Chirp sign-in,
  and from "Sign in again").
- Done in Phase 5: vault entries reach the server only as locked stubs sealed with the vault key, so even a `records:read-locked` API key can't read them.
- Done in Phase 6: an optional AI container for phones that can't run the AI.

### 2.4 Open source

- Licenses: AGPL-3.0 for the server, so hosted copies must share changes. The app is GPL-3.0-or-later with an app-store permission (decided 2026-12-07, see `LICENSE` and `NOTICE.md`). Nib (`mascot/` and the drawing code in `lib/widgets/nib/`) and the AI-generated welcome-screen images (`BG1`–`BG4.webp`) are CC BY-NC-SA 4.0, to block commercial use (decided 2026-12-08). A section 7 permission in `NOTICE.md` lets the GPL app include them; a commercial fork must remove them. The names "Chirp Journal", "MAgPIE" and "Nib", the icon and the logos stay trademarks. The other backgrounds are Unsplash photos under the Unsplash License.
- Decided 2026-12-08: the Firebase client config stays in the repo. It identifies the project but isn't a secret (data is protected by the security rules and API key restrictions), and it's already in the public history. Contributors use their own project with `flutterfire configure` (see CONTRIBUTING.md).
- Done 2026-12-08: gitleaks over the full history of both repos. The server is clean; the app's only findings are the Firebase client keys and CocoaPods checksums, recorded in `.gitleaksignore`. GitHub private vulnerability reporting is on for both repos.
- Done: `CONTRIBUTING.md`, `CODE_OF_CONDUCT.md`, `SECURITY.md`, issue
  templates and `docs/ARCHITECTURE.md` in both repos (the server's without
  an architecture guide; its CONTRIBUTING.md covers the layout).

---

## Phase 3: moods, look and feel, habits

### 3.1 Moods (done, tested on the Pixel_8 emulator, not yet on a phone)

Spec: `docs/superpowers/specs/2026-12-08-moods-design.md`. The score and feeling tables, colours and faces are in `lib/services/moods.dart`. The maths for the analytics screen is in `lib/services/mood_stats.dart`.

- **Data**: an entry has an optional score (1 to 5, the old `mood` field 15) and any number of feelings from a fixed list of 17 (`feelings`, HiveField 20). The app setting `AppData.askMoodOnNewEntry` is HiveField 21, on by default. Feelings sync, import and export with the entry.
- **Picker**: a mood button in the editor's top bar opens a sheet with five Nib faces and the feeling chips. Changes save as they are made. The chosen mood also shows in a small row under the labels.
- **New-entry prompt**: when the user leaves a new entry that has text or media and no mood, the sheet opens with Skip and Done. It never shows on an entry that is re-opened. The off switch is in Settings, Appearance.
- **Search**: a Mood filter chip for score and feelings. An entry matches a feeling filter if it has at least one of the chosen feelings.
- **Home and lists**: Home cards with no photo are filled with the mood colour. List rows show a mark before the time: Nib's face on a tinted chip for a scored entry, or a small dot in the feeling's colour when the entry only has feelings. Colour fills are a soft 30% tint, not the full colour (decided 2026-12-08: "it shouldn't be shouting"). Full colour stays on small marks: the feelings-only dot, the trend line, the feeling bars.
- **Analytics** (`/moods`, drawer item "Moods", `lib/screens/moods/`): Month or Year range with back and forward arrows, a mood calendar, a trend line chart, feeling bars, and "Brighter days" and "Harder days" lists for labels and places. In the Year view, tapping a month switches to that month. Uses `fl_chart` (new dependency).
- **Standalone editor route**: `/journal`, opened with `openEntry(id)` in `lib/screens/journal/journal_page.dart`. It shows an entry on top of any screen, so back returns to the same place. Analytics uses it. The map (3.6) and the PDF preview can reuse it.
- Vault entries are counted only while the vault is unlocked (Phase 5).
- Next: try it on a phone, then fix what turns up.

### 3.2 Mood backgrounds (done, tested on the Pixel_8 emulator, not yet on a phone)

Spec: `docs/superpowers/specs/2026-12-08-mood-backgrounds-design.md`. The
choosing logic is in `lib/services/backgrounds.dart`; the doodles, layout and
painter are in `lib/widgets/backgrounds/` (CC BY-NC-SA like Nib).

- **What it shows**: the mood picks the background, so it shows how the writer felt. A dense, faint wallpaper of thin line doodles behind the editor, like a chat wallpaper, in the mood's colour. Nib's collection (gem, key, button, feather, letter, pencil, journal) appears on every mood; each score adds its own doodles (great: balloons, suns, party hats; awful: storm clouds, inside-out umbrellas, crumpled pages); each of the entry's feelings adds one doodle. No mood, no background.
- **Layout**: one 360 px square, packed largest first and repeated, so it stays still when the keyboard opens. Same entry, same pattern every time (seeded from the entry id).
- **Controls**: Settings, Appearance, "Mood backgrounds" (`AppData.moodBackgrounds`, HiveField 22, on by default). Per entry, the editor menu's "Hide background" sets `backgroundId` to `'none'`, which syncs.
- Body text keeps at least 7:1 contrast over the doodles (tested). Nothing is drawn with high contrast on.

### 3.3 Writing prompts (done, tested on the Pixel_8 emulator, not yet on a phone)

Spec: `docs/superpowers/specs/2026-12-09-prompts-design.md`. The prompts are in
`lib/services/prompt_library.dart` (99 prompts, 11 in each of 9 topics, CC
BY-NC-SA like Nib). Picking today's prompt is in `lib/services/prompts.dart`.

- **Why**: to help with the blank page and to build a writing habit.
- **Data**: an entry stores only `promptId`, which syncs. The prompt shows as a header above the entry, not as text in it. The header has a remove button, with Undo.
- **Today's prompt**: one per day, worked out from the date (never stored), so it is the same all day on every device. It leans on the latest mood from the last 3 days without saying so. After a hard day (score 1 or 2) it picks from gratitude, small joys and comfort. After an okay day it picks from noticing, curiosity and people. After a good day it picks from savouring, looking ahead and people. Prompts used in the last 90 days are skipped.
- **Where it shows**: a card at the top of Home (hidden once there is an entry today, or with Settings, Appearance, "Daily prompt" off, `AppData.showDailyPrompt`, HiveField 23). It is also the daily reminder's text: tapping the reminder opens a new entry with that prompt.
- **Blank page**: a new, empty entry suggests today's prompt, with shuffle ("Another prompt") and "Use this", unless that day already has an entry. Typing or adding media hides it; picking a mood doesn't.
- **Empty entries**: a new entry left with nothing in it, or only a prompt, is thrown away when the editor closes. A mood or feelings alone are enough to keep it.
- **Library**: drawer item "Prompts" (`/prompts`), every prompt by topic. Tapping one starts an entry from it.

### 3.4 Rant mode and tea (done, tested on the Pixel_8 emulator, not yet on a phone)

Spec: `docs/superpowers/specs/2026-12-09-rant-and-tea-design.md`. Drafts are in `lib/services/draft_entries.dart`, the let-go log in `lib/services/let_go_log.dart`, tea in `lib/services/tea.dart`, the rant page in `lib/screens/rant/`, the crumple in `lib/widgets/rant/` (CC BY-NC-SA like Nib).

- **Why**: some things are better said and thrown away. Other things you want to keep track of as they develop.
- **Starting**: the + button (and the Rant and Tea app shortcuts) offers Entry, Rant or Tea.
- **Rant**: a full-screen editor with everything but the prompt (photos, video, voice notes, labels, people, mood, location). Nothing is saved until the writer picks Keep it, Keep it private or Let it go. Let it go crumples the page into a ball, tosses it away, and Nib says a short rhyme. Nothing is written to Hive or synced, and only the time is logged. Media added during a rant is deleted on Let it go, and anything left after the app was killed is swept on the next start.
- **Let-go log**: only the times. It syncs as one record (`stats-letgo`, merged as a union, locked on the server) and shows as "Let go N times" on the Moods screen for the month or year shown, when N is more than 0. Older app versions skip the record.
- **Tea**: an entry kind written in the normal editor. It starts private; closing a new one asks Keep it or Keep it private. "Add update" in the top bar adds a dated heading.
- **People**: tea and rant entries hold any number of names (chips with "Add", suggesting names used before). The app never asks who it is about.
- **Private**: any entry can be made private from the editor menu. Private entries are hidden from Home, Media, Calendar, search, On This Day, prompts, notifications and the mood charts. The drawer item "Private" unlocks with fingerprint or device PIN and lists them. This hid, it did not encrypt. Replaced by the vault in Phase 5: "Make private" became "Move to vault", the Private screen is gone, and the settings became "Always put rants in the vault" and "Always put tea in the vault".
- **Marks and search**: Home rows and cards show a flame for a rant and a cup for tea, after the mood mark. Search has Rant, Tea and People filters (People matches an entry with any chosen name).
- **Data**: `kind` (HiveField 21, `'rant'` or `'tea'`, null for a normal entry) and `people` (HiveField 22) on the entry; `alwaysPrivateRants` and `alwaysPrivateTea` (HiveFields 24 and 25) in `AppData`. They sync, import and export with the entry.
- Older app versions on another phone don't hide private entries and drop `kind` and `people` when they edit an entry. Accepted: updating your own phones closes the gap.
- Next: try it on a phone, then fix what turns up.

### 3.5 PDF export (done, tested on the Pixel_8 emulator, not yet on a phone)

Spec: `docs/superpowers/specs/2026-12-10-pdf-and-map-design.md`. Text conversion, what prints, and the builder are in `lib/services/pdf/`; the options sheet and preview in `lib/widgets/pdf/`. Fonts (Inter, Noto Emoji, SIL OFL) are bundled in `.assets/fonts/pdf/` so PDFs build offline.

- **Why**: to share entries with friends and keep a printed copy.
- **Share one entry**: editor, Share, "Share as PDF". A sheet picks what goes in: Photos and Mood on; Place, People and Labels off by default. Choices are remembered on the phone.
- **Export**: Settings, Import & export, "Export as PDF". Range: this month, this year, all, or chosen dates. Everything on except "Include private entries". Drafts never go in.
- **Layout**: A4 (Letter in the US and Canada), 2 cm margins, "N of M" page numbers, a cover page for exports. Oldest first; each day starts with a date heading that never sits alone at a page's foot. Each entry prints time, Rant/Tea label, place/labels/people, Nib's face with the mood and feelings, the prompt, the text (headings, lists, checklists, quotes, code, links), photos (one full width or two per row, resized to 1600 px) and a count of videos and voice notes. No mood backgrounds.
- A preview screen offers Share and Print.

### 3.6 Places and the map (done, tested on the Pixel_8 emulator, not yet on a phone)

Spec: same as 3.5. Places are in `lib/services/places.dart`, the map in `lib/screens/map/`, the editor's place sheet in `lib/widgets/place_sheet.dart`, settings in `lib/screens/settings/location_settings.dart`.

- **Settings, Location**: "Save places" (`AppData.saveLocation`, HiveField 26, off by default; turning it on asks for location permission) and "Look up place names" (`AppData.lookUpPlaceNames`, HiveField 27, on; names come from the phone's geocoder, which on Android asks Google; off keeps coordinates and typed names only).
- **New entries** dated today take the phone's position when Save places is on. A photo added to an entry with no place gives it the photo's location.
- **Find places from your photos** (Settings, Location; the map's menu and empty state): a one-time sweep over every kept entry (private too) with photos and no place. Never overwrites a place. Photos picked from the gallery often have their location removed, and the result says so.
- **Editing**: tap the place in the editor's header or "Place" in its menu: rename, use where I am now, choose on map, remove.
- **Map** (drawer item "Map", `/map`): MapLibre with OpenFreeMap tiles (no key, OpenStreetMap data). Pins in the accent colour; nearby pins group into numbered stacks. Tap a pin to open the entry, a stack for a sheet of its entries, newest first. Opens on the user (blue dot) when location is allowed, else fits all pins. Private entries and drafts never show. Empty state offers turning on Save places and finding places from photos.
- Android needs AGP 8.9.1 for `maplibre_gl` (androidx.core 1.17).

### 3.7 Streaks and badges (done, tested on the Pixel_8 emulator, not yet on a phone)

Spec: `docs/superpowers/specs/2026-12-11-streaks-and-badges-design.md`. The rule is in `lib/services/streaks.dart` (pure Dart), badge counting in `lib/services/badges.dart`, the moment queue in `lib/services/streak_moments.dart`, checks and per-phone memory in `lib/services/streak_service.dart`, the screens in `lib/screens/streaks/` and the badge art in `lib/widgets/badges/`.

- **One rule**: the streak is worked out from the entries each time, so two phones agree and no counter is synced. The drawer line, the streak screen, the dialogs and the 20:00 streak notification all use it.
- **What counts**: a day is written when an entry was made on it, a rant was let go on it, or a tea update heading was added on it. Entries made after `streakRulesStart` (2026-12-12) count only if made within 2 days of their date, so backfilling old gaps does nothing. Older entries count wherever they are dated. Private entries count.
- **Freezes**: one earned every 7 days in a row, up to 2 held. A missed day spends one on its own.
- **Repair**: a gap of at most 2 days can be filled by writing an entry dated on the missed day. A freeze spent on that day comes back.
- **Streak screen** (`/streaks`, drawer streak line): current and longest streak, freezes, this week, a month calendar (written days in a light tint, today ringed in the full colour, frozen days marked) and the badges. Opening it, and the app coming back, work the streak out again, so a day that ended while the app stayed open counts.
- **Moments**: full-screen pages with Nib: freeze used, repair offer, restored, about to end (after 17:00, today unwritten, streak of 2 or more, once a day), milestone (3, 7, 14, 30, 50, 100, 200, 365, then every 100) and badges earned. They show after the editor closes, never while writing. Only writing on this phone celebrates; opening, resuming, sync, import and restore store what was reached without a screen. When a sync brings entries or let-gos, what they reach without this phone's own writing (entries made and rants let go here since sign-in) is marked shown at once, even with an editor open, so a new phone whose first sync outlasts the open check, or a milestone another phone reached, never celebrates here. Several frozen days share one screen, and a two-day repair offer names both days. What was shown is kept per phone in Hive box `streak_<uid>`.
- **Badges**: Streak, Entries, Moods, Photos, Prompts and Weekends, each in bronze, silver and gold. Once earned, a badge is kept even if the count drops. Each is a trinket in Nib's nest drawn in code (lantern, pen nib, mood ring, locket, old key, pocket watch). Earned ones glint and twinkle, the lantern flame flickers and the watch hands turn. Unearned ones are grey and still, on a dimmer disc. In dark mode a badge sits on a light paper disc. "Remove animations" stops all motion. The art is CC BY-NC-SA, listed in `NOTICE.md`.
- **Sync and export**: earned badges sync as one record (`stats-badges`, a union keeping the earliest time of each id, like `stats-letgo`). The zip export holds them in `badges.json` and import reads them back.
- Older app versions skip the `stats-badges` record and `badges.json`, and keep their own streak count (which reads 0 until the writer has written today).
- Next: try it on a phone, then fix what turns up.

---

## Phase 4: capture anywhere (done)

What shipped:

- **One second a day** (`/clips`, drawer item): a month grid of daily clips. Record, pick from the gallery or take a video already in an entry, trim it to the clip length (1–5 s, Settings › One second a day), replace or delete it. A clip is a `JournalModel` with `kind: 'clip'`; it syncs and backs up like any entry, counts as a written day for streaks, and stays out of Home, Media, Calendar, search, On This Day, PDF export, the map and badges.
- **The movie**: This month, Last month, This year or custom dates, portrait or landscape, keep sound on or off. Clips not on this phone yet are fetched by a sync first (up to 60 s). Each clip is fitted with black bars and has its date at the bottom of its picture; sound is evened out (−20 dBFS RMS, −20 to +12 dB, peak at most −1 dBFS, near silence left alone); a 2.5 s Chirp Journal outro with Nib ends it. Save to the phone's "Chirp Journal" album or share. Media3 Transformer on Android, AVFoundation on iOS (`chirp/video`).
- **Shortcuts and widget**: "Today's second" joins the app shortcuts. An Android home-screen widget has New entry, Photo, Video, Voice and Today's second (fewer when narrow), with a tick once today's clip is saved.
- **Daily clip reminder**: Settings › Notifications › One second a day reminder (off by default, 20:00), skipped on days that already have a clip.
- **Dictation**: a mic in the editor (normal, rant and tea) that types what you say at the cursor, with a live bar above the keyboard. It uses only the phone's on-device recognizer (Android 12+, iOS on-device models) and explains when that isn't available; on Android 13+ it offers to download a missing language. Settings › Dictation picks the language. Behind a `Dictation` interface for Phase 6's Whistle.
- **Share to Chirp** (Android): text, links, photos, videos and audio shared from other apps become one new entry that opens.

The original plan:

- **App shortcuts and home-screen widgets**: new entry, take photo, record video, record voice, and record today's one-second clip.
- **One second a day**: record or pick one second of video per day and stitch them into a movie. `ffmpeg_kit` is retired, so use native APIs (Media3 Transformer on Android, AVFoundation on iOS) through a small platform channel.
- **Local speech-to-text**: dictate entries on the device, with no audio leaving the phone. Use the platform recognizer in offline mode first. Cactus Compute's Whistle (16.9 MB, on-device) comes in Phase 6.
- **Share to Chirp** (Android): other apps can share text, links, photos, videos or audio to Chirp, which makes a new entry with them and opens it. iOS needs a share extension with App Groups, so it waits for an Apple developer account.

Spec: `docs/superpowers/specs/2026-12-12-capture-anywhere-design.md` (one second a day, Android widget, daily clip reminder, dictation, share to Chirp).

---

## Phase 5: the vault (done)

Tested on the Pixel_8 emulator, not yet on a phone. Spec: `docs/superpowers/specs/2026-12-13-vault-design.md`. Plan: `docs/superpowers/plans/2026-12-13-vault.md`. The code is in `lib/services/vault/`, `lib/screens/vault/` and `lib/widgets/vault/`, plus the native channel `chirp/vault` (`VaultChannel.kt`, `VaultChannel.swift`) for the fingerprint key and the recents picture.

- **Who it guards against** (decided 2026-12-13): people who pick up the phone, including ones who know the phone's PIN or have a fingerprint on it, like a partner.
- **Unlocking**: the writer's own vault PIN (6 or more digits, typed on the app's own keypad), an optional fingerprint, or the recovery code. No TOTP. Fingerprint is off by default, warns that anyone whose fingerprint or face is on the phone can open the vault, never falls back to the phone's PIN, and turns itself off when a fingerprint or face is added. After 5 wrong PINs in a row the app waits 30 seconds, doubling with each further wrong PIN up to 1 hour; the wait survives restarts. Nothing is ever wiped.
- **Keys**: one random vault key per account, kept wrapped three ways: by the PIN (PBKDF2-SHA256, 600,000 iterations, about 2 s in a debug build on the emulator), by the recovery code (24 characters in six groups, shown once at setup with no copy button) and, per phone, by a hardware key that needs a strong biometric. The PIN and recovery copies sync as the `vault-key` record. The vault key is only ever in memory, and only while unlocked.
- **Putting entries in**: "Move to vault" in the editor menu, "Keep it in the vault" for rants and tea, and "Always put rants in the vault" and "Always put tea in the vault" in Settings, Appearance. Moving in never asks for the PIN; the first time, it sets up the vault. "Take out of vault" (unlocked only) puts an entry back. Entries made private before Phase 5 went into the vault at setup.
- **On the phone**: a vault entry is a stub (`privacyLevel = 2`): the whole entry sealed with AES-256-GCM in `sealed`, with only its id, dates, tea update days and encrypted media names readable. Its photos, videos and voice notes become `.cjm` files. `privacyLevel = 1` means waiting to go in: hidden, never synced, sealed at the next unlock. Plain files are deleted only after the encrypted copy is written and opens.
- **Locked**: vault entries don't exist anywhere in the app: Home, Pinned, Media, Calendar, the map, search, Moods, On This Day, notifications, prompts, the widget and exports. The streak still counts their days, without showing anything else.
- **Unlocked**: vault entries show on Home, Pinned, Media, Calendar, the map, search and Moods with a small lock icon. Search gets a Vault filter. PDF and ZIP export ask each time whether to include them, warning that anyone who opens the file can read them. On This Day, notifications, prompts and the widget never use them. Photos and voice notes are decrypted in the background; a video when it is opened.
- **Locking**: the vault button at the top of the main screen; leaving the app (not for the pickers, camera, share sheets and permission dialogs the app opens itself); 5 minutes without a touch (Settings, Vault: 1, 5 or 15 minutes); sign-out. Locking saves and closes any editor, media viewer or PDF preview showing a vault entry, deletes the decrypted media and clears decoded photos from memory. While unlocked, the app's picture in the recents screen is blank.
- **Settings, Vault**: Change PIN, Use fingerprint, Lock after, Make a new recovery code, and "What the vault protects". "Forgot PIN?" on the unlock screen sets a new PIN from the recovery code.
- **Sync**: stubs sync like any entry and merge without the vault key, so sync runs while locked and nothing plain reaches Drive or the server. Drive record files of vault entries are re-created instead of updated, so Drive's history keeps no plain copy. If two phones make a vault offline, the earlier one wins everywhere and the other phone moves its entries over. An older app version can't overwrite a stub with an empty copy.
- **Android backup**: Auto Backup leaves out the secure-storage files (wrong-PIN count, the list of decrypted media) and the fingerprint copy (`res/xml/backup_rules.xml`, `res/xml/data_extraction_rules.xml`).
- **Removed**: the Private drawer item and screen (`/private`) and `private_auth.dart`.
- **Known limits** (accepted, and said in Settings, Vault):
  - Someone technical who gets the `vault-key` record (from the writer's Google account, the Chirp password, or an API key with `records:read-locked`) can try every PIN on a computer, where the waits don't apply. A longer PIN makes that much harder.
  - Changing the PIN or the recovery code re-wraps the same key and re-encrypts nothing, so an old copy of the record (a phone that hasn't synced, a backup) still opens with the old one.
  - The dates, last-changed times and tea update days of vault entries can be read from the phone's raw storage and from Drive.
  - The wrong-PIN wait follows the phone's clock, so someone who can change the clock can shorten it.
  - App versions released before Phase 5 show vault entries as empty private entries and can't open them. Update every phone; the release is a major version.
- **Tested on the Pixel_8 emulator** (Android 16, 2026-12-13): setup and the recovery code; a rant with a photo and an entry with a video in the vault, hidden on Home, Media, Calendar, the map, search and Moods while locked and back with lock icons after unlocking; the vault photo and video open and play; locking by the button, the Home key and 1 minute idle; the photo picker and cropper don't lock; wrong-PIN waits of 30 s then 60 s, kept across a restart; recovery code to a new PIN; fingerprint on, unlocking with it, and switched off by enrolling a second finger; a blank recents picture; no plain copy of a vault entry or its media left in the app's storage after locking; server sync with vault entries.
- Not yet tested: a second phone getting the vault through Google Drive (sees nothing until the PIN, then the entries), a real phone, and iOS beyond building.
- Next: try it on a phone, including a second phone syncing the vault, then fix what turns up.

---

## Phase 6: local AI and Nib

The AI on the phone was built from 2026-12-14 to 2026-12-15. Design:
`docs/superpowers/specs/2026-12-14-local-ai-and-nib-design.md`. The AI on
the writer's server followed on 2026-12-15, on `feat/server-ai` here and
`feat/ai` in the server repository. Design:
`docs/superpowers/specs/2026-12-15-server-ai-design.md`.

- **Done:** opt-in download (Light 150 MB: Whistle, Mirage, embeddings;
  Nib 1.2 GB adds Qwen3-1.7B), device checks, llama.cpp + Cactus through
  one C shim, worker isolate. Talk to Nib by text or voice with reactions,
  cited entries, a care card and a summary saved as an entry. Whistle
  dictation. Smart search by meaning, photo and place (vault only while
  unlocked). People pages, made only after asking, synced as
  `stats-people`. Tone from the writer's style. Shiny-moment reminders.
  Nib in empty states and onboarding.
- **Done, on the server:** Nib and smart search for phones that can't run
  them, each behind its own sheet and switch. An optional llama.cpp container
  next to the Chirp server runs the same models. Vault entries are never
  sent, and the server keeps nothing it's asked. Dictation, photo
  recognition and people pages stay on phones that can run them.
- **Tested on the Pixel_8 emulator** with 3 GB of memory against a server on
  a Mac (2026-12-15): both sheets and switches, talking to Nib, search by
  meaning, the AI stopping mid-talk and coming back.
- **Running on a home server** (2026-12-15, CasaOS, 2013 quad-core i7, no
  graphics card): Nib gets ready in about 10 seconds while you type, then
  answers in 3 to 7; about 15 seconds if the models were asleep. Checked
  from the emulator over HTTPS, search included.
- **Not done:** checks on a real phone (speed was measured on the emulator
  only), and the AI on an iPhone against a server.


- **Models to add (decided 2026-12-12)**: Cactus Compute's **Whistle** for speech-to-text (16.9 MB, Apache 2.0, replaces or backs up the platform recognizer behind Phase 4's `Dictation` interface), and Cactus Compute's **Mirage** to analyse the photos and videos added to entries (feeds 6.4 smart search).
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

1. **Rant mode**: resolved in Phase 3.4 (see the spec).
