# Rant mode and tea (Phase 3.4) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add rant entries (with Let it go), tea entries (with people and updates), private entries behind device auth, and a synced let-go log.

**Architecture:** Entries gain `kind` and `people`. The global entry lists split into all / visible / private, and editor code looks entries up with one `findEntry(id)` helper. A rant is a *draft* entry: `DraftEntries` holds it in memory, and `JournalEntriesController` routes saves for draft ids there instead of Hive, so the normal `Journal` editor works unchanged on it. The let-go log is a per-account set of times, synced as one extra record that older apps skip.

**Tech Stack:** Flutter, GetX, Hive (`hive_generator`), flutter_quill, flutter_animate, local_auth, quick_actions.

**Spec:** `docs/superpowers/specs/2026-12-09-rant-and-tea-design.md`

## Global Constraints

- **One commit for the whole feature (user).** Tasks do NOT commit. The controller makes a single commit at the end: `feat: rant mode, tea, private entries and the let-go log (phase 3.4)`, no Co-Authored-By trailer.
- HiveField numbers: `JournalModel` 21 = `kind`, 22 = `people`; `AppData` 24 = `alwaysPrivateRants`, 25 = `alwaysPrivateTea`. Never reuse. Run `dart run build_runner build --delete-conflicting-outputs` after model changes; don't hand-edit `.g.dart`.
- `kind` values: `null` (normal), `'rant'`, `'tea'`. Unknown values are kept and treated as normal.
- Private = `privacyLevel > 0`; making private sets `1`.
- Anything that changes an entry outside `JournalEntriesController` bumps `updatedAt`.
- Read the account as `AccountService.instance.uid`.
- `flutter analyze` must report no issues; `flutter test` must pass. Run `dart format` only on files you edited.
- Never run tests on the physical phone (wipes app data). Manual checks on the `Pixel_8` emulator only.
- New code-drawn art (crumple) is CC BY-NC-SA like `lib/widgets/backgrounds/`; say so in a header comment.
- UI copy is plain and kind; nothing comments on ranting as a problem.

## Review Focus

1. **Let-go leaves nothing behind**: after Let it go, `journalBox` has no new key, the pending-media files are deleted, and no sync push happened. (Task 3 tests.)
2. **Normal entries save exactly as before** once the controller routes drafts: a non-draft save still hits Hive, bumps `updatedAt`, schedules sync. (Task 3 test.)
3. **A private entry opened from the Private screen is editable**: the editor finds it with `findEntry`, saves it, and it stays out of Home. (Task 2 test.)
4. **Two phones' let-go logs merge without loss**, including when one pull is a full scan. (Task 4 test.)
5. **Leaving a rant with only media (no text)** still asks before discarding, and discarding deletes that media. (Task 6 widget test.)

---

### Task 1: Let-go animation and Nib's rhymes (user checkpoint)

**Files:**
- Create: `lib/widgets/rant/let_go_animation.dart`, `lib/services/nib_rhymes.dart`
- Test: `test/let_go_animation_test.dart`

**Interfaces:**
- Produces: `const List<String> nibLetGoRhymes` (the six rhymes from the spec, verbatim, `\n` between lines); `String pickRhyme({String? last, Random? random})` never returns `last`; `class LetGoAnimation extends StatefulWidget { const LetGoAnimation({required Widget page, required VoidCallback onDone, String? rhyme}); }` — `page` is what gets crumpled (wrapped in a `RepaintBoundary` and snapshotted), `onDone` fires after Nib's line has shown ~2.5 s or on tap.

- [ ] **Step 1: Tests.** `pickRhyme` never repeats `last` over 200 seeded draws; all rhymes have exactly 2 lines. Widget test: pumping `LetGoAnimation` then `pumpAndSettle` shows a `NibMascot` and the rhyme text, and tapping calls `onDone` once. With `MediaQuery(disableAnimations: true)` the Nib + rhyme appear within the first 400 ms (no crumple).
- [ ] **Step 2: Run** `flutter test test/let_go_animation_test.dart` — FAIL.
- [ ] **Step 3: Implement.** Phases per spec: crumple ~700 ms (snapshot via `RenderRepaintBoundary.toImage`, drawn by a `CustomPainter` that pulls the corners in, scales toward a ~72 px ball, and strokes crease lines in `colorScheme.outline` in the thin stroke style of `crumpledPage()` in `lib/widgets/backgrounds/doodles.dart`), arc off the right edge with spin ~600 ms, then `NibMascot` with `NibExpression.happy` fades in above the rhyme. Use `flutter_animate` or `AnimationController`s — builder's choice.
- [ ] **Step 4: Run** the test — PASS. `flutter analyze` clean.
- [ ] **Step 5: Checkpoint (controller, not the subagent).** Add a temporary debug-only harness, run on `Pixel_8`, record the screen (`adb shell screenrecord`), show the user. Adjust until the user is happy, then remove the harness.

### Task 2: Data fields, entry lists and `findEntry`

**Files:**
- Modify: `lib/models/journal_model.dart`, `lib/models/app_data_model.dart` (+ regenerated `.g.dart`), `lib/services/journal_import.dart`, `lib/shared/variables.dart`, `lib/services/controllers.dart` (`updateJournalEntriesList`), `lib/services/functions.dart` (`updateLabels`, `changeDate`, `exportJournal`, streak callers), `lib/screens/journal/journal.dart`, `journal_grid.dart`, `media_carousel.dart`, `journal_text_edit_toolbar.dart`, `lib/widgets/mood/mood_prompt.dart`, `lib/services/sync/sync_service.dart:499`, `lib/services/controllers.dart` streak calls
- Create: `lib/services/entry_lookup.dart`
- Test: `test/entry_kinds_test.dart`, extend `test/journal_import_test.dart`, `test/hive_migration_test.dart`

**Interfaces:**
- Produces:
  - `JournalModel.kind` (`String?`, field 21), `JournalModel.people` (`List<String>`, field 22, `defaultValue: <String>[]`, never null), both in constructor, `toJson`, `toMap`/`fromMap`, `fromJson`, `chirpEntryFromJson`. Getters `bool get isRant => kind == 'rant'`, `bool get isTea => kind == 'tea'`, `bool get isPrivate => privacyLevel > 0`.
  - `AppData.alwaysPrivateRants`, `AppData.alwaysPrivateTea` (`bool`, default false).
  - In `variables.dart`: `final RxList<JournalModel> allJournalEntries` (live, incl. private, newest first); `journalEntriesList` now holds only `privacyLevel == 0`; `final RxList<JournalModel> privateEntriesList`; `final RxInt entryRevision` bumped on every list rebuild and every draft update.
  - `lib/services/entry_lookup.dart`: `JournalModel? findEntry(String id)` — draft (Task 3 adds the draft check; in this task leave a `// Task 3` hook or read an empty map) then `allJournalEntries`.
- Rules: every editor-side lookup by id (`journal.dart:289`, `journal_grid.dart:61,109`, `media_carousel.dart:55,103`, `journal_text_edit_toolbar.dart:40`, `functions.dart:1405,1752`, `mood_prompt.dart:31`) uses `findEntry`; their `ever(journalEntriesList, …)` watchers become `ever(entryRevision, …)`. Export (`functions.dart:2050,2097`) and every `getConsecutiveDaysWithEntries(...)` call use `allJournalEntries`. Search index, `compileJournalEntries`, Home, Media, Calendar keep reading `journalEntriesList` (so they hide private entries for free).

- [ ] **Step 1: Tests.** `kind`/`people` round-trip through `toJson`→`chirpEntryFromJson` and through a Hive box; an unknown kind `'diary'` survives; a record without field 22 reads `people == []`. A controller test with three entries (one `privacyLevel: 1`): `journalEntriesList` has 2, `privateEntriesList` has 1, `allJournalEntries` has 3, `findEntry(privateId)` returns it, `compiledJournalEntriesList` has no label that only the private entry uses. Saving the private entry via the controller keeps it out of `journalEntriesList`.
- [ ] **Step 2: Run** them — FAIL.
- [ ] **Step 3: Implement** fields, build_runner, list split, `findEntry`, call-site moves listed above.
- [ ] **Step 4: Run** `flutter test` (all) and `flutter analyze` — PASS / clean.

### Task 3: Draft entries (rant storage) and pending media

**Files:**
- Create: `lib/services/draft_entries.dart`
- Modify: `lib/services/entry_lookup.dart`, `lib/services/controllers.dart` (`saveEntriesToLocalStorage`, `removeMediaFromEntry`, `deleteEntry`), `lib/main.dart` (startup sweep), media-adding call sites that save files for an entry (`journal.dart` `_handleImagePaste`, `journal_floating_action_button.dart` `_add`, `functions.dart` `saveFile` callers used by the editor)
- Test: `test/draft_entries_test.dart`

**Interfaces:**
- Produces (`DraftEntries`, static, in-memory):
  - `static void start(JournalModel entry)`; `static bool isDraft(String id)`; `static JournalModel? get(String id)`; `static void update(JournalModel entry)` (bumps `entryRevision`); `static JournalModel? take(String id)` (removes, returns).
  - Pending media (SharedPreferences key `rantPendingMedia`, a `List<String>` of `"<image|video|audio>:<fileName>"`): `static Future<void> trackMedia(MediaType type, String fileName)`, `static Future<void> keepMedia()` (clears list), `static Future<void> discardMedia()` (deletes each file via `AppFunctions().deleteFile`, clears list), `static Future<void> sweepOnStart(Iterable<JournalModel> all)` (deletes pending files no entry lists, clears list).
- Controller rules: `saveEntriesToLocalStorage(JournalModel e)` where `DraftEntries.isDraft(e.id!)` → `DraftEntries.update(e)` and return (no Hive, no sync, no streak). `removeMediaFromEntry` for a draft deletes the files and updates the draft. `deleteEntry` of a draft → `take` + `discardMedia`. Where the editor adds media to an entry, if the entry is a draft also call `trackMedia`.
- `findEntry` checks `DraftEntries.get(id)` first.

- [ ] **Step 1: Tests.** With a temp Hive box: `start` a draft, save it through the controller 3×, add a tracked image file → `journalBox.isEmpty`, the sync stub's `scheduleSoon` count is 0, `findEntry(id)` returns the edited draft. `take` + `discardMedia` → file gone, prefs list empty. `sweepOnStart` deletes a pending file not listed by any entry and keeps one that is. A non-draft save still writes to Hive and sets `updatedAt` (Review Focus 2).
- [ ] **Step 2: Run** — FAIL. **Step 3: Implement.** Call `sweepOnStart(allJournalEntries)` once after the journal box opens. **Step 4: Run** all tests + analyze — PASS.

### Task 4: Let-go log and its sync

**Files:**
- Create: `lib/services/let_go_log.dart`
- Modify: `lib/services/sync/sync_backend.dart` (`SyncPull`, `SyncBackend`), `sync_engine.dart`, `drive_sync_backend.dart`, `server_sync_backend.dart`, `sync_service.dart` (wire the store), `lib/services/controllers.dart` (`UserController` opens/closes the log with the journal box), `lib/services/functions.dart` (`exportJournal`), `lib/services/journal_import.dart` (import)
- Test: `test/let_go_log_test.dart`, extend `test/sync_engine_test.dart`, `test/drive_sync_backend_test.dart`, `test/journal_import_test.dart`

**Interfaces:**
- Produces:
  - `class LetGoLog` — per account, Hive box `letgo_<uid>` key `'times'` (`List<int>` UTC ms). `static LetGoLog get instance`; `Future<void> open(String uid)`, `Future<void> close()`; `RxSet<int> times`; `Future<void> record([DateTime? at])`; `Future<bool> merge(Iterable<int> other)` (union; true if changed); `int countBetween(DateTime start, DateTime end)` (start inclusive, end exclusive).
  - `abstract class SyncLetGoStore { Set<int> read(); Future<void> write(Set<int> times); }` (engine dependency, faked in tests).
  - `SyncPull.letGo` (`List<int>?`, null = not in this pull). `SyncBackend.pushLetGo(List<int> times, DateTime updatedAt)`.
  - Record id `stats-letgo`; payload `{'format': 2, 'kind': 'letgo', 'times': [...], 'updatedAt': iso}`. `SyncRecord.fromJson` must keep returning null for it.
  - `const letGoRecordId = 'stats-letgo';` in `sync_backend.dart`.
- Engine rule (in `run`, after `_apply`): if `pull.letGo != null`, merge into the store. Then if `store.read().length != state.read('letgo/pushed')`, call `pushLetGo` with all times and write `letgo/pushed = length`. `_forgetSyncedMarks` also clears `letgo/pushed`.
- Server: push through `client.putRecord(cipher.recordId(letGoRecordId), …, locked: true)`; in pull decode, a payload with `kind == 'letgo'` sets `letGo`.
- Drive: stored as its own file named like records (use the backend's record naming for id `stats-letgo`); pull reads it into `letGo` and never into `records`.
- `record` schedules a sync soon (as an entry save does). Deleting the account's local data (wherever the journal box is deleted, e.g. `JournalEntriesController.clear` / account deletion) also deletes the `letgo_<uid>` box.
- ZIP export adds top-level `"letGo": [...]`; import merges it into `LetGoLog`.

- [ ] **Step 1: Tests.** `record`/`countBetween` boundaries (an event exactly at `end` not counted). Engine with fake backend: phone A has {1,2}, remote has {2,3} → after run local {1,2,3} and a push of {1,2,3}; second run with no changes pushes nothing; a full-scan pull re-pushes once. `SyncRecord.fromJson(letGoPayload) == null` (older apps skip it). Drive backend test: pull returning the stats file yields `letGo` and no record. Import of a ZIP JSON with `letGo: [5]` adds 5.
- [ ] **Step 2: Run** — FAIL. **Step 3: Implement.** **Step 4: Run** all tests + analyze — PASS. Also run `test/server_sync_integration_test.dart` if it runs locally (skip if it needs a server and say so).

### Task 5: Private access

**Files:**
- Create: `lib/screens/private/private_screen.dart`, `lib/services/private_auth.dart`
- Modify: `lib/services/routes.dart` (`/private`), `lib/widgets/drawers_widget.dart` (item "Private", lock icon, after "Prompts"), `lib/screens/journal/journal.dart` (menu item **Make private** / **Make not private**)
- Test: `test/private_screen_test.dart`

**Interfaces:**
- Consumes: `privateEntriesList`, `findEntry`, `openEntry(id)`.
- Produces: `Future<PrivateAuthResult> authenticatePrivate()` with `enum PrivateAuthResult { ok, cancelled, noDeviceLock }` — uses `LocalAuthentication`, reason "Unlock your private entries", `biometricOnly: false`, never calls `exit`. `isDeviceSupported() == false` → `noDeviceLock`. `PrivateScreen` locks again (pops) on `AppLifecycleState.paused`.
- Menu toggle sets `privacyLevel` 1/0 and saves via the controller. Making private while open in the two-pane layout sets `selectedEntryId.value = ''`.

- [ ] **Step 1: Tests** (inject the auth function): `ok` → list shows private entries newest first with Home's row widget and a one-line note "Private entries are hidden, not encrypted. Google Drive sync stores them as normal." (copy builder may polish; must mention Drive). `cancelled` → screen pops. `noDeviceLock` → message "Set up a screen lock on this device to use private entries." Toggling private from the menu moves the entry between lists.
- [ ] **Step 2–4:** FAIL → implement → PASS + analyze.

### Task 6: Starting entries, the rant flow, shortcuts

**Files:**
- Create: `lib/widgets/new_entry_sheet.dart`, `lib/screens/rant/rant_page.dart`, `lib/widgets/rant/rant_choice_sheet.dart`
- Modify: `lib/screens/top_level_wrapper.dart` (`JournalCreationFloatingAction.onPressed` opens the sheet), `lib/services/routes.dart` (`/rant`), `lib/screens/journal/journal.dart` (draft-aware: no prompt header / blank-page suggestion / `_discardIfBlank` for drafts; top bar shows **Done** for drafts; people chips row), `lib/config/quick_actions.dart`, `lib/services/app_actions.dart`
- Test: `test/rant_flow_test.dart`, extend `test/journal_editor_test.dart`

**Interfaces:**
- Consumes: `DraftEntries`, `LetGoLog.instance.record`, `LetGoAnimation`, `pickRhyme`, `showMoodSheet`, `NewEntries.mark`, `AppData.alwaysPrivateRants`.
- Produces: `Future<void> startEntry(NewEntryKind kind, {NewEntryPageType? page})` with `enum NewEntryKind { entry, rant, tea }` in `new_entry_sheet.dart` — `entry` = today's FAB behaviour; `rant` = `DraftEntries.start(JournalModel(id, timestamp, kind: 'rant'))` then `Get.toNamed('/rant', arguments: id)`; `tea` = Task 7's creation (call `createTeaEntry()` from Task 7; stub it in this task as a normal entry with `kind: 'tea', privacyLevel: 1`). `Future<RantChoice?> showRantChoiceSheet(BuildContext, {required bool alwaysPrivate})`, `enum RantChoice { keep, keepPrivate, letGo }`.
- Sheet rows: **Entry** (`Icons.edit_outlined`), **Rant** (`Icons.local_fire_department_outlined`), **Tea** (`Icons.emoji_food_beverage_outlined`).
- Shortcuts (order, user): New entry, Take a photo, Add a video, Record a voice note, Rant (`new_rant`), Tea (`new_tea`); both call `startEntry`.
- RantPage = full-screen `Scaffold` hosting `Journal(entryId: id)`; **Done** → choice sheet. With `alwaysPrivate` the sheet offers **Keep it (private)** and **Let it go**.
  - keep / keepPrivate: `final e = DraftEntries.take(id)!`, set `privacyLevel` 0/1, `DraftEntries.keepMedia()`, `NewEntries.mark(id)`, save via controller, then `showMoodSheet` if `e.mood == null` and `askMoodOnNewEntry`, then pop.
  - letGo: replace body with `LetGoAnimation(page: <editor>, rhyme: pickRhyme(last: …), onDone: pop)`; before animating: `DraftEntries.take(id)`, `discardMedia()`, `LetGoLog.instance.record()`.
  - Back (`PopScope`): text or media present → dialog "Let this rant go?" with **Let it go** / **Keep writing**; empty → `take` and pop, nothing logged.

- [ ] **Step 1: Tests.** FAB tap shows three rows. Rant → type → Done → Let it go: `journalBox.isEmpty`, `LetGoLog.times.length == 1`, rhyme shown. Rant → Keep it private: box has one entry with `kind 'rant'`, `privacyLevel 1`, absent from `journalEntriesList`. Rant with only an image and back → dialog; Let it go deletes the image file (Review Focus 5). Empty rant back → no dialog, nothing logged. Rant page shows no prompt suggestion. `alwaysPrivateRants` → two choices only.
- [ ] **Step 2–4:** FAIL → implement → PASS + analyze.

### Task 7: Tea, people, settings

**Files:**
- Create: `lib/widgets/people_chips.dart`, `lib/services/tea.dart`
- Modify: `lib/screens/journal/journal.dart` (Add update action, people row, tea closing sheet), `lib/widgets/new_entry_sheet.dart` (real `createTeaEntry`), `lib/screens/settings/appearance.dart` (two switches)
- Test: `test/tea_test.dart`

**Interfaces:**
- Produces: `Future<void> createTeaEntry({NewEntryPageType? page})` (like today's FAB, `kind: 'tea'`, `privacyLevel: 1` always, `NewEntries.mark`). `void addTeaUpdate(QuillController c, {required DateTime now, DateTime? lastUpdate})` inserts at the end a new line with header 3 text `"Update · 12 Dec 2026"` (or `"Update · 12 Dec 2026, 14:05"` when `lastUpdate` is the same calendar day), then a blank line with the cursor on it. `DateTime? lastTeaUpdate(Document d)` finds the last such header. `List<String> addPerson(List<String> people, String name)` trims, ignores blank and case-insensitive duplicates, keeps order. `Iterable<String> knownPeople(Iterable<JournalModel>)` from `allJournalEntries`.
- PeopleChips shown on tea and rant entries under labels: chips with delete, "+ Add" opens a field with suggestions. Saves via controller.
- Closing a new tea entry (`NewEntries.isNew`, has content, `alwaysPrivateTea` off): sheet **Keep it** (→ `privacyLevel 0`, save) / **Keep it private**; dismiss = private. Then the usual mood prompt. Empty new tea → discarded as today.
- Appearance switches: "Always keep rants private", "Always keep tea private".

- [ ] **Step 1: Tests.** `addTeaUpdate` header text both cases and cursor position; `addPerson` dedupe ("Sam" then "sam" → one); `createTeaEntry` → private and `isTea`; closing sheet Keep → visible on Home list; dismiss → still private; setting on → no sheet.
- [ ] **Step 2–4:** FAIL → implement → PASS + analyze.

### Task 8: Marks, filters, Moods stat, docs

**Files:**
- Modify: `lib/screens/home/home_rows.dart` (+ Home cards in `lib/screens/home/home.dart`) — small mark before time: rant `Icons.local_fire_department_outlined`, tea `Icons.emoji_food_beverage_outlined`, after the mood mark; `lib/services/search_index.dart` (`SearchSource.kind`, `.people`; `SearchFilters.kinds` `Set<String>`, `.people` `Set<String>`; match: kind in set, any person in set), `lib/widgets/search_results.dart` (filter chips **Rant**, **Tea**, **People**), `lib/screens/moods/moods_screen.dart` ("Let go N times" for the range, only N > 0, using `LetGoLog.countBetween`), `docs/ROADMAP.md` (3.4 section like 3.3's), `docs/ARCHITECTURE.md` if it lists entry fields, `CLAUDE.md` key-files table (`draft_entries.dart`, `entry_lookup.dart`, `let_go_log.dart`, `lib/screens/rant/`, `lib/screens/private/`)
- Test: extend `test/search_index_test.dart`, `test/home_rows_test.dart`, `test/moods_screen_test.dart`

- [ ] **Step 1: Tests.** Filter `kinds: {'tea'}` returns only tea; `people: {'Sam'}` matches an entry with `['Sam','Ana']`; Home row for a rant shows the flame icon; Moods screen shows "Let go 2 times" with two times in range and nothing with zero.
- [ ] **Step 2–4:** FAIL → implement → PASS + analyze. Then `graphify update .`.

### Final (controller)

- [ ] Whole-branch review; fix findings.
- [ ] `flutter analyze` clean, `flutter test` all pass.
- [ ] Manual run on `Pixel_8`: each flow in the spec, including private screen auth and both shortcuts.
- [ ] One commit on `feat/rant-tea` with spec, plan and code. Don't push or merge without asking.
