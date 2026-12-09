# Rant mode and tea (Phase 3.4): design

Status: approved by the user, 2026-12-09. Decisions marked
"user" came from the conversation. "Claude's call" marks the rest.

## Why

Two new ways to write, for two different needs (user):

1. **Rant**: get something out without holding back. Sometimes saying it is
   enough and you don't want a record of it, so a rant can be **let go**:
   crumpled up, thrown away, never saved or synced.
2. **Tea / gossip**: keep track of what's going on with people and add to
   the story as it develops.

Both can be personal, so both can be **kept private**. The vault comes in
Phase 5, so for now private means hidden behind a fingerprint or PIN (user
picked option A).

## Goals

- Tapping the ✏️ button (FAB) offers three choices: **Entry**, **Rant**, **Tea** (user).
- **Rant**: everything a normal entry has except a prompt: toolbar, photos,
  videos, voice notes, labels, mood, location (user). Nothing is stored as an
  entry until the writer chooses **Keep it**, **Keep it private** or
  **Let it go** (user).
- **Let it go**: a paper-crumple animation, the ball arcs off-screen, then
  Nib says a short rhyme (user). Nothing of the rant is written anywhere.
- **Let-go log**: every let-go records only its time. The log syncs (user)
  and shows as a stat on the Moods screen (user agreed).
- **Tea**: an entry kind written in the normal editor, with a teacup mark, its
  own search filter, and **Keep it** / **Keep it private** when a new one is
  closed (user). An **Add update** button adds a dated heading inside the
  entry (user agreed).
- **People**: tea and rant entries hold any number of people (user). The app
  never asks who it's about. In Phase 6 the AI fills this in from the text of
  tea and kept rant entries (user).
- **Settings**: "Always keep rants private" and "Always keep tea private" (user).
- **Private**: private entries vanish from Home, Media, Calendar, search and
  the mood charts. A drawer item **Private** unlocks with fingerprint or PIN
  and lists them. Any entry can be made private or not from the editor menu
  (user agreed).

## Non-goals

- Encryption of private entries. That's the vault (Phase 5), which takes over
  these entries.
- Working out people automatically (Phase 6 AI).
- A separate "people" screen or people stats.
- Undoing a let-go. Gone is gone.

## Anti-goals

- Any trace of a let-go rant: not in Hive, sync, logs, analytics, crash
  reports or notifications, and none of its media left in the app's media
  folders. If any of that happens, the feature has failed even if it
  looks right.
- Private entries leaking into Home cards, On This Day, notifications,
  prompts, charts, or search's label and place lists.
- Judging the writer. Nib's rhymes are kind and never comment on what was
  written or on ranting itself as a problem.

## Approaches (decided)

**Syncing the let-go log** (user picked A):
- **A. A new kind of sync record.** One "stats" record per account holding
  the list of let-go times, merged as a set union across devices (nothing is
  ever lost). Drive stores it as one more file. The server stores it as one
  more encrypted blob, and no server change is needed: it keeps `id`,
  `updatedAt` and an opaque `data` per record (checked in
  `chirp-journal-server/lib/src/store.dart`). Older app versions skip it,
  because `SyncRecord.fromJson` returns null when there's no `entry` (to be
  confirmed by a test).
- B. Each let-go as a hidden empty entry. Rejected: older versions would show
  blank entries, and every list would need to filter them.
- C. Firestore. Rejected: doesn't work for server accounts.

**The rant page.** First decided as a separate `RantPage` with only the text
editor and toolbar. The user then asked for everything but the prompt
(media, labels, mood, location), so copying the editor would duplicate most
of `journal.dart` (983 lines). Claude's call now: give `Journal` a **draft
mode**. Its six save calls (lines 139, 271, 314, 332, 768, 780) go through
one save hook. In normal mode the hook saves to `JournalEntriesController`
as today. In draft mode it only updates the in-memory `JournalModel`, and
new media is tracked so Let it go can delete it. Tests
must show normal mode saves exactly as before.

**The crumple** (user picked): built here with `flutter_animate` (already a
dependency) and a `CustomPainter`, not a Lottie file (styles clash with Nib's
thin lines, the licence varies per file, and it would mean a new package) and
not `fabric_ui_animation` (two months old, 80 downloads, unverified uploader).
Build it first as a throwaway version and show it to the user on the
Pixel_8 emulator before building the rest on it (user agreed).

## Data

`JournalModel` (next free fields after 20):
- `@HiveField(21) String? kind`: `null` = normal entry, `'rant'`, `'tea'`.
  Unknown values are kept and treated as normal (Claude's call, same rule as
  `feelings`).
- `@HiveField(22, defaultValue: <String>[]) List<String> people`: names, kept
  in the order added, no duplicates (case-insensitive). Never null.
- Both go through `toJson`/`fromJson`, `journal_import.dart`, sync, and ZIP
  export, exactly as `feelings` does.
- Privacy uses the existing `privacyLevel`: `1` = private. Only four places
  filter on it today (On This Day in `home_rows.dart`, notifications, prompts,
  the Moods screen). Home, Pinned, Media, Calendar and search don't, and
  `compileJournalEntries` builds search's label and place lists from every
  entry. Hiding private entries is mostly new work (see Private below).

`AppData` (next free fields after 23):
- `@HiveField(24, defaultValue: false) bool alwaysPrivateRants`
- `@HiveField(25, defaultValue: false) bool alwaysPrivateTea`

Let-go log:
- Stored per account in the existing per-user sync state box
  (`sync_state_<uid>`) or a small `letgo_<uid>` box (builder's choice), as a
  set of UTC millisecond times.
- Synced as one record with a reserved id (Claude's call: `stats-letgo`),
  shape `{format: 2, kind: 'letgo', times: [...], updatedAt}`. Merge = union,
  `updatedAt` = now when the merged set differs from the remote copy.
  `SyncRecord` grows a second payload type, or a sibling `StatsRecord` goes
  through the same backend calls. The builder picks whichever touches less.
- Server push marks it `locked: true` (Claude's call): third-party API keys
  need the vault scope to see how often the writer rants.
- Included in the ZIP export as `letGo: [...]` and merged on import (Claude's
  call).
- Removed with everything else when the account's data is deleted.

## Behaviour

### Starting

Tapping the FAB opens a small bottom sheet with three rows: **Entry**
(pencil), **Rant** (a flame or speech-burst icon), **Tea** (teacup). Entry
does what the FAB does today. Other "new entry" buttons (prompt cards,
library) stay as plain entries (Claude's call).

App shortcuts (long-press the app icon) gain **Rant** and **Tea** (user),
handled by `AppActions` like the others. **Order** (user picked): New entry,
Take a photo, Add a video, Record a voice note, Rant, Tea. Most Android
launchers show only 4 or 5 shortcuts and iOS shows 4, so Rant and Tea are the
ones a launcher cuts first; the user accepted that.

### Rant

- Opens full-screen over any layout (also on tablets, not in the two-pane
  detail; Claude's call), as the `Journal` editor in draft mode. It has
  everything a normal entry has except the prompt header and blank-page
  suggestion (user): toolbar, photos, videos, voice notes, labels, people,
  mood, location.
- Media added while ranting is saved to the normal media folders (the media
  viewers look files up there by name), and each file name is recorded as
  "pending" in SharedPreferences. **Keep** clears the pending list. **Let it
  go** deletes the files. On every app start, pending files that no entry
  lists are deleted, in case the app was killed mid-rant (Claude's call).
  Draft entries are never in Hive, so sync never uploads their media.
- A **Done** button opens the choice sheet: **Keep it**, **Keep it private**,
  **Let it go**. With "Always keep rants private" on, the first two collapse
  into a single **Keep it (private)**. Let it go is always offered.
- **Keep**: clear the pending media list, then save the in-memory `JournalModel`
  (`kind: 'rant'`, `privacyLevel` 0 or 1) through `JournalEntriesController`,
  mark it new, and open the mood picker like any new entry unless a mood was
  already picked. Then close the page.
- **Let it go**: play the crumple, record the time in the let-go log, sync
  later as usual, show Nib's rhyme, close.
- **Back / close without choosing**: if there's any text or media, ask "Let this rant
  go?" with **Let it go** and **Keep writing**. Empty: just close, nothing
  logged.
- If the app goes to the background or is killed, the rant is lost and not
  counted (Claude's call: safest, and matches "never saved").
- Kept rants show a small speech-burst mark on Home rows, like the mood mark
  (Claude's call), and a **Rant** search filter alongside **Tea**.

### Let it go animation

1. Snapshot the page (text and toolbar hidden first, so only the paper and
   writing remain).
2. ~700 ms: the sheet pinches in from the corners. Thin crease lines in the
   theme's outline colour, in the same stroke style as `crumpledPage()` in
   `lib/widgets/backgrounds/doodles.dart`, draw in. It shrinks to a ball.
3. ~600 ms: the ball arcs up and off the right edge with a little spin.
4. Nib (`NibMascot`, a calm pose such as `Peek`) fades in centred, with
   one rhyme under it. It stays until tapped, then the page closes.
- Respects reduced motion: skip 2 and 3, fade straight to Nib.

### Nib's rhymes

Picked at random, never the same twice in a row. The user reviews wording
before merge:

- "Scrunched it up and let it fly. / That one's gone, so let it lie."
- "Out it went, a paper ball. / You don't owe it room at all."
- "Crumple, toss, and off it goes. / Lighter now? Nib thinks so."
- "That was heavy, now it's air. / Nothing kept, and nothing there."
- "Said it all and set it free. / Just the sky now, you and me."
- "Tossed away without a trace. / Take a breath, you've got the space."

### Tea

- FAB → Tea creates an entry with `kind: 'tea'` exactly as Entry does, opened
  in the normal editor. It **always starts `privacyLevel: 1`** (user), so the
  editor's early saves and the sync run ~5 s later never expose it before the
  writer has chosen: hidden from Home, and pushed to the server `locked`.
- **Add update** in the editor's top bar (tea entries only) inserts, at the
  end of the document, a heading line "Update · 12 Dec 2026" (date in the
  app's date format, time if it's the same day as the last update; Claude's
  call), and puts the cursor on a new line under it. It bumps `updatedAt`.
- **People**: a chip row under the labels row on tea and rant entries, with "+ Add"
  that suggests names already used in any entry's `people`. Never prompted.
- **Closing a new tea entry** (only once, via `NewEntries`) with content
  shows **Keep it** / **Keep it private**, then the usual new-entry mood
  prompt if that setting is on (Claude's call). **Keep it** sets
  `privacyLevel: 0` and bumps `updatedAt`. **Keep it private** or dismissing
  the sheet leaves it private (user). With "Always keep tea private" on, this
  sheet is skipped. Empty new tea entries are thrown away
  like any empty entry.
- Teacup mark on Home rows and cards; **Tea** filter in search (and a
  **People** filter: an entry matches if it has any chosen person; Claude's
  call).

### Private

- Private (`privacyLevel > 0`) entries are hidden from Home (list and
  Pinned), Media, Calendar, search (results and its label and place lists),
  mood charts, On This Day, prompts and notifications. The Map (Phase 3.6)
  must follow the same rule. Best done with one shared "visible entries"
  filter that these screens read from (Claude's call). The app has no
  home-screen widgets yet; Phase 4 widgets must follow the same rule.
- A drawer item **Private** asks for device authentication (`local_auth`,
  biometric or device PIN) and then lists private entries newest first, with the same rows as Home. It
  stays unlocked until the user leaves the screen or the app goes to the
  background (Claude's call). This needs a new auth function:
  `PerformAppAuthentication.authenticate()` in `config/local_auth.dart` calls
  `exit(0)` on failure or cancel and says "access Chirp Journal". A cancel
  here just stays on the previous screen.
- Editor menu: **Make private** / **Make not private** on any entry. Making an
  entry private while it's open in the two-pane layout closes the pane.
- No device lock set up: explain that a screen lock is needed and don't open
  (Claude's call).
- Google Drive sync still uploads private entries unencrypted until the vault
  exists. The Private screen says this in one line (Claude's call). The
  server already marks them locked.

### Moods screen

A "Let go N times" line for the selected range, under the existing stats,
shown only when N > 0 (Claude's call). No chart.

## Older app versions (accepted)

Versions already released don't know `kind`, `people`, or most privacy
filtering. A second phone still on one of them shows private entries on Home,
Media and Calendar, and editing an entry there drops its `kind` and `people`
when it syncs back. The user accepted this (2026-12-09): the app ships only
to the Play internal track, so updating one's own phones closes the gap. No
forced-update or major-version release plan.

## Constraints

- HiveField numbers never reused. Regenerate adapters with build_runner.
- Anything that changes an entry outside `JournalEntriesController` bumps
  `updatedAt`.
- Read the account with `AccountService.instance.uid`.
- `flutter analyze` clean, tests for the model fields, let-go log merge, old
  app skipping the stats record, the "nothing written on let-go" rule (Hive
  box untouched), private filtering, and Add update.
- Nib art is CC BY-NC-SA. New crumple art drawn in code goes with the
  backgrounds' licence (CC BY-NC-SA, like `lib/widgets/backgrounds/`).
- Tested on the Pixel_8 emulator, not on the phone (device tests wipe app
  data).

## Left to the builder

Icons, exact sheet styling, where the let-go log box lives, `SyncRecord`
vs a sibling type, animation curves and timings within the ranges above.
