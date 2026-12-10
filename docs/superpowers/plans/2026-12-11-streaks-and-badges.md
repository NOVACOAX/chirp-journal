# Streaks and Badges Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One streak rule with freezes and repair, a streak screen, full-screen moments with Nib, and badges drawn as trinkets in Nib's nest that sync between phones.

**Architecture:** The streak and badge counts are pure Dart worked out from the entries every time (`streaks.dart`, `badges.dart`, `streak_moments.dart`), like `mood_stats.dart`. One per-account Hive box, `streak_<uid>`, holds earned badges (synced as `stats-badges`, built like `stats-letgo`) and what this phone has shown. `StreakService` recomputes where the streak is recalculated today and runs the moment checks. Badge art is a `CustomPainter` in `lib/widgets/badges/`, built in parallel against a placeholder.

**Tech Stack:** Flutter, GetX, Hive, flutter_test. No new packages.

**Spec:** `docs/superpowers/specs/2026-12-11-streaks-and-badges-design.md`

## Global Constraints

- Branch: `feat/streaks`, one branch for code and art. No `Co-Authored-By` trailers in commits.
- Days are the phone's local calendar dates.
- Counted entry: created no earlier than the start of its date and no later than the end of the second day after it. Ids that aren't plausible creation times (whole number of microseconds between 2015-01-01 and now + 1 day) count as on time. Entries created before `streakRulesStart` count wherever they're dated.
- Freezes: one at every 7th day in a row, at most 2 held.
- Milestones: 3, 7, 14, 30, 50, 100, 200, 365, then every further 100.
- "About to end": first check of the day at or after 17:00, not written today, `current` ≥ 2.
- Badge thresholds (bronze/silver/gold): streak 7/30/100, entries 10/100/500, moods 7/30/100, photos 10/100/500, prompts 5/25/100, weekends 4/12/52.
- Metal gradients: bronze `#f0b77a`→`#7a4a1e`, silver `#ffffff`→`#6d7884`, gold `#fff3a8`→`#a8760a`; outline `#3a2f2a`. Sparkles 1/2/3. Unearned: greys, ~35% opacity, still.
- Glint sweep ~1.3 s every ~4.5 s; twinkle ~2.8 s cycle; per-badge phase offset; no motion when `MediaQuery.disableAnimations` or `TickerMode` off.
- Badge art and doodle-style files carry the CC BY-NC-SA header used in `lib/widgets/backgrounds/doodles.dart`, and `NOTICE.md` lists them.
- Wording stays kind; never more than one "about to end" a day; no moment while an editor, sheet or dialog is open.
- Format only edited files with `dart format`. Run `graphify update .` after code changes.

## Review Focus

1. **Sync arrives after open**: second phone, yesterday written on the other phone. The open check must wait for the first sync (≤ 15 s) before announcing a freeze or a repair. Test in Task 8.
2. **Update day**: a long history with backdated catch-up entries made before `streakRulesStart` keeps its streak. Test in Task 1.
3. **Repair returns a freeze**: Monday frozen, then a Monday entry made Tuesday → freeze back, day written. Test in Task 1.
4. **Fresh phone / import**: the first check on a journal with history, and the check after a zip import, store badges and milestones without screens. Test in Task 3 and Task 8.
5. **Two-pane editor**: on wide screens the pane's editor stays open; a moment due after writing waits until no editor is open instead of showing over it. Test in Task 8.

---

### Task 1: The streak rule

**Files:**
- Create: `lib/services/streaks.dart`, `lib/services/tea_headings.dart`
- Modify: `lib/services/tea.dart` (move `_months`, `_updatePrefix`, `teaUpdateHeading` into `tea_headings.dart`; `tea.dart` does `export 'tea_headings.dart' show teaUpdateHeading;`)
- Test: `test/streaks_test.dart`

**Interfaces:**
- Produces:
  - `final DateTime streakRulesStart = DateTime(2026, 12, 12);`
  - `DateTime? entryCreatedAt(String? id, DateTime now)`: null when not plausible.
  - `List<DateTime> teaUpdateDays(String? deltaJson)`: dates of `Update · D Mon YYYY[, HH:MM]` lines. Pure: `jsonDecode`, join string inserts, split lines. Must not import Flutter (`quill_json.dart` does, so don't use it).
  - `enum StreakDay { written, frozen, missed }`
  - `class RepairOffer { final List<DateTime> days; final int streakBefore; }` (days oldest first)
  - `class StreakState { final int current; final int longest; final int freezes; final bool writtenToday; final DateTime? currentStart; final Map<DateTime, StreakDay> days; final RepairOffer? repairable; bool get atRisk => !writtenToday && current >= 1; static const empty; }`
  - `Set<DateTime> writtenDays(Iterable<JournalModel> entries, Iterable<int> letGoMillis, DateTime now)`
  - `StreakState computeStreak(Set<DateTime> written, DateTime now)`

- [ ] **Step 1: Write failing tests** in `test/streaks_test.dart` (fixed `now = DateTime(2026, 12, 20, 12)`; entries via a helper `e(DateTime ts, {DateTime? made, String? kind, String? json, int privacy = 0})` whose id is `made ?? ts` in microseconds):
  - `entryCreatedAt`: `'1796940406000000'` → a 2026 date; `'abc'`, `'1'`, a value past now + 1 day → null.
  - `writtenDays`: entry made same day counts; dated Mon made Wed counts; made Thu doesn't; dated tomorrow made today doesn't; dated today made yesterday doesn't; made before `streakRulesStart` with any gap counts; non-numeric id counts; private entry counts; a let-go time counts its day; a tea entry (`kind: 'tea'`) with an `Update · 18 Dec 2026` heading counts 18 Dec only if 18 Dec lies between the entry's created day and its `updatedAt` day.
  - `computeStreak`: 5 days through today → current 5, writtenToday true; through yesterday only → current 4, atRisk true; 7 in a row → freezes 1; 21 in a row → freezes 2 (capped); a gap after 7 written → day `frozen`, current 7, freezes 0, and the next freeze needs 7 more written days; gap with no freeze → current counts from after the gap, `longest` keeps the old run; empty set → `StreakState.empty`.
  - Repair: written 10–17 Dec, missed 18, 19 (no freeze, run < 7), now 20 Dec → `repairable.days == [18, 19]`, `streakBefore == 8`; now 21 Dec → `repairable` null (18 Dec window closed); streakBefore 1 → null.
  - Repair returns a freeze: same history with 7+ days before the 18th, 18th frozen; adding 18th to `written` → day `written`, freezes back to 1.
  - Crosses month boundaries (30 Nov – 2 Dec).

- [ ] **Step 2:** `flutter test test/streaks_test.dart` → FAIL (missing file).

- [ ] **Step 3: Implement.** Walk from the first written day to today, one day at a time (`DateTime(y, m, d + 1)`, never `add(Duration(days: 1))`, so DST can't skip a day):

```text
streak = 0, run = 0, freezes = 0, longest = 0
for day in first..today:
  if day in written: streak++; run++; if run % 7 == 0 and freezes < 2: freezes++
                     mark written; longest = max(longest, streak)
  elif day == today: (nothing; at risk)
  elif streak > 0 and freezes > 0: freezes--; run = 0; mark frozen
  else: if streak > 0 { gap = (start: day, streakBefore: streak) }; streak = 0; run = 0; mark missed
```

`repairable`: the most recent `gap` whose missed days (from its start up to the next written day or yesterday) all have `day + 2 days, end of day` ≥ now, and `streakBefore` ≥ 2. `currentStart`: the first day of the run that `current` counts (frozen days included).

- [ ] **Step 4:** `flutter test test/streaks_test.dart test/tea_test.dart` → PASS.
- [ ] **Step 5:** Commit `feat: one streak rule with freezes and repair`.

### Task 2: Badge counts and a placeholder badge

**Files:**
- Create: `lib/services/badges.dart`, `lib/widgets/badges/badge_art.dart` (placeholder)
- Test: `test/badges_test.dart`

**Interfaces:**
- Consumes: `StreakState`, `writtenDays` (Task 1).
- Produces:
  - `enum BadgeKind { streak, entries, moods, photos, prompts, weekends }`, `enum BadgeTier { bronze, silver, gold }`
  - `const Map<BadgeKind, List<int>> badgeThresholds` (Global Constraints values)
  - `String badgeId(BadgeKind kind, BadgeTier tier)` → `'entries-1'` (tier index + 1); `({BadgeKind kind, BadgeTier tier})? parseBadgeId(String id)`
  - `Map<BadgeKind, int> badgeCounts(Iterable<JournalModel> entries, StreakState streak)`: streak = `longest`; entries = live entries; moods = distinct days with `mood != null`; photos = sum of `images.length`; prompts = entries with `promptId != null`; weekends = distinct Saturdays (a Sunday maps to the day before) among `streak.days` marked `written`.
  - `Set<String> reachedBadges(Map<BadgeKind, int> counts)` (every tier at or under the count)
  - `BadgeTier? topTier(BadgeKind kind, Map<String, int> earned)`
  - `Map<String, int> mergeEarned(Map<String, int> a, Map<String, int> b)`: union, earliest time wins.
  - `String badgeTitle(BadgeKind)`, `String badgeDescription(BadgeKind, BadgeTier)` (wording is the implementer's, warm and plain).
  - Widget `BadgeArt({super.key, required BadgeKind kind, BadgeTier? tier, double size = 80, bool animate = true, Duration phase = Duration.zero})`. Placeholder: a Material icon in a circle of the tier's mid colour, grey at 35% when `tier == null`. Task 9 replaces the body; the constructor must not change.

- [ ] **Step 1: Failing tests:** thresholds give `reachedBadges({entries: 100})` ⊇ `{'entries-1','entries-2'}` and not `'entries-3'`; `badgeCounts` per kind (mood days dedupe, Sat+Sun one weekend, private entries counted); `mergeEarned({'a':5}, {'a':3,'b':9}) == {'a':3,'b':9}`; `parseBadgeId('photos-3')` → photos/gold, junk → null; `BadgeArt` pumps for every kind × tier and null.
- [ ] **Step 2:** run → FAIL. **Step 3:** implement. **Step 4:** `flutter test test/badges_test.dart` → PASS.
- [ ] **Step 5:** Commit `feat: badge counts and a placeholder badge`.

### Task 3: Deciding which moments to show

**Files:**
- Create: `lib/services/streak_moments.dart` (pure)
- Test: `test/streak_moments_test.dart`

**Interfaces:**
- Consumes: `StreakState`, `RepairOffer` (Task 1), badge ids (Task 2).
- Produces:
  - `bool isMilestone(int n)`
  - `enum MomentKind { freezeUsed, repairOffer, restored, aboutToEnd, milestone, badges }` (this order is the show order)
  - `class StreakMoment { final MomentKind kind; final int count; final int freezes; final DateTime? day; final List<String> badgeIds; }`
  - `class MomentMemory { Set<String> shownMilestones; Set<String> announcedFrozen; String? lastRiskDay; Set<String> repairOffered; String? pendingRepair; bool baselined; toJson/fromJson }`. Keys: days as `yyyy-mm-dd`; a milestone as `'<currentStart>@<n>'`.
  - `({List<StreakMoment> moments, MomentMemory memory, Set<String> newlyEarned}) planMoments({required StreakState state, required MomentMemory memory, required Set<String> reached, required Set<String> earned, required DateTime now, required bool celebrate})`

Rules (from the spec's moments table):
- Not `baselined`: mark every frozen day announced, every milestone ≤ `current` shown, return `newlyEarned = reached - earned`, no moments, `baselined = true`.
- freezeUsed: each frozen day in the last 7 days not in `announcedFrozen` → one moment (`day`, `count: current`).
- repairOffer: `state.repairable` whose first day isn't in `repairOffered` → moment with `day` = first missed day, `count` = `streakBefore`; record it and set `pendingRepair`.
- restored: `pendingRepair` set and that day is now `written` → moment, clear `pendingRepair`; if the offer expired (`repairable` null and the day not written), clear silently.
- aboutToEnd: `now.hour >= 17`, `!writtenToday`, `current >= 2`, `lastRiskDay != today` → moment (`freezes` filled); set `lastRiskDay`.
- milestone (only when `celebrate`): `writtenToday` and the largest milestone ≤ `current` not shown for `currentStart` → one moment; mark all ≤ `current` shown. Without `celebrate`, mark them shown silently.
- badges: `newlyEarned = reached - earned` always; a `badges` moment only when `celebrate` and non-empty.

- [ ] **Step 1: Failing tests:** `isMilestone` for 3, 365, 400, 1000 true and 4, 366, 450 false; baseline run yields no moments and marks everything; each rule fires once and not again with the returned memory; aboutToEnd at 16:59 no, at 17:00 yes, second call same day no; `celebrate: false` gives no milestone/badges moments but still returns `newlyEarned`; order of a multi-moment result follows `MomentKind`; repair → restored sequence; expired offer clears silently; memory JSON round-trips.
- [ ] **Step 2–4:** run → FAIL; implement; `flutter test test/streak_moments_test.dart` → PASS.
- [ ] **Step 5:** Commit `feat: decide which streak moments to show`.

### Task 4: Streak store, service and the app's existing streak

**Files:**
- Create: `lib/services/streak_service.dart`
- Modify: `lib/services/functions.dart:1899-1943` (`getConsecutiveDaysWithEntries` calls `StreakService.instance.recompute()` and sets `AppData.streak` from it), `lib/services/controllers.dart:82,163,354` (open/close/clear beside `LetGoLog`), `lib/services/notification_planner.dart` and `lib/services/notifications.dart:195`, `test/notification_planner_test.dart`
- Test: `test/streak_service_test.dart`

**Interfaces:**
- Consumes: Tasks 1–3.
- Produces: `class StreakService` (singleton `instance`, like `LetGoLog`):
  - `static String boxName(String uid) => 'streak_$uid';` keys `'earned'` (Map<String,int>) and `'memory'` (MomentMemory JSON)
  - `Future<void> open(String uid)`, `close()`, `clear()` (clears `earned` and `memory`), `String? get uid`
  - `DateTime Function() clock` (settable, default `DateTime.now`) used for every "now"
  - `final Rx<StreakState> state; final RxMap<String, int> earned;`
  - `void recompute()`: `writtenDays(allJournalEntries, LetGoLog.instance.times, now)` → `computeStreak`.
  - `Future<bool> mergeEarned(Map<String, int> other)` (returns whether anything changed; schedules sync like `LetGoLog.record`)
  - `MomentMemory get memory; Future<void> saveMemory(MomentMemory)`; `Future<void> addEarned(Set<String> ids, DateTime at)`
- `planNotifications` gains `StreakState? streak` (required in practice); the streak block uses `streak.writtenToday`, `streak.current`; title stays `'Keep your $n-day streak'`, body `"You haven't written today yet."` plus `' A freeze will cover today if you miss it.'` when `freezes > 0`. Delete `streakEndingOn` and its test; `notifications.dart` passes `StreakService.instance.state.value`.

- [ ] **Step 1: Failing tests:** service opens a temp Hive box, `mergeEarned` keeps earliest time and reports change, `clear` empties both keys, `recompute` reflects `allJournalEntries`; planner tests rewritten to pass a `StreakState` (tonight alert at 2+, none at 1, tomorrow's alert when written today, freeze line when `freezes: 1`).
- [ ] **Step 2–4:** run → FAIL; implement; `flutter test test/streak_service_test.dart test/notification_planner_test.dart` → PASS.
- [ ] **Step 5:** `flutter analyze` clean, commit `feat: streak service replaces the old streak count`.

### Task 5: Sync earned badges as `stats-badges`

**Files:**
- Modify: `lib/services/sync/sync_backend.dart`, `sync_engine.dart`, `drive_sync_backend.dart`, `server_sync_backend.dart`, `sync_service.dart:303,515`
- Test: `test/sync_engine_test.dart`, `test/drive_sync_backend_test.dart` (extend `FakeBackend`)

**Interfaces:**
- Produces (mirroring let-go; leave the let-go code as it is):
  - `const badgesRecordId = 'stats-badges';` `Map<String, dynamic> badgesPayload(Map<String, int> earned, DateTime updatedAt)` with `'kind': 'badges'`, `'earned': {...}`; `({Map<String, int> earned, DateTime? updatedAt})? badgesFromPayload(Object? raw)`
  - `SyncPull` gains `Map<String, int>? badges` and `DateTime? badgesUpdatedAt`
  - `SyncBackend.pushBadges(Map<String, int> earned, DateTime updatedAt)`
  - `abstract class SyncBadgeStore { Map<String, int> read(); Future<void> write(Map<String, int> earned); }`; `SyncEngine({..., this.badges})`
  - Engine state keys `'badges/pushed'` (a signature string: sorted `id:time` joined by `,`) and `'badges/at'`; merge with `mergeEarned`; push when the merged signature differs from `badges/pushed`.
  - Drive file `entry-stats-badges.json`, read like the let-go file (several copies merged). Server: under `cipher.recordId(badgesRecordId)`, sent `locked: true`.
  - `SyncService` passes `_BadgeStore` (reads `StreakService.instance.earned`, writes via `mergeEarned`) when `StreakService.instance.uid == uid`.

- [ ] **Step 1: Failing tests:** two phones each with one badge end with both, earliest time kept; nothing pushed when unchanged; an older client's `SyncRecord.fromJson` on the badges payload returns null; Drive: own file, never a record; a pull with a cursor has `badges` only when it changed.
- [ ] **Step 2–4:** run → FAIL; implement; `flutter test test/sync_engine_test.dart test/drive_sync_backend_test.dart test/server_sync_integration_test.dart` → PASS.
- [ ] **Step 5:** Commit `feat: sync earned badges`.

### Task 6: Badges in the zip export and import

**Files:**
- Modify: `lib/services/journal_import.dart` (`badgesExportName = 'badges.json'`, `String badgesExportJson(Map<String, int>)` → `{"badges": {...}}`, `JournalZipImportResult.badges`), `lib/services/functions.dart:2141` (write it next to `let_go.json`) and `:2281` (merge via `StreakService.instance.mergeEarned`, then `StreakService.instance.checkAfterImport()` from Task 8; until Task 8 lands, call `recompute()`)
- Test: `test/journal_import_test.dart`

- [ ] **Step 1: Failing tests:** a zip with `badges.json` returns the map; a zip without it returns `{}`; malformed values skipped.
- [ ] **Step 2–4:** run → FAIL; implement; `flutter test test/journal_import_test.dart` → PASS.
- [ ] **Step 5:** Commit `feat: earned badges in the export`.

### Task 7: The streak screen

**Files:**
- Create: `lib/screens/streaks/streaks_screen.dart`, `lib/screens/streaks/streak_calendar.dart`, `lib/screens/streaks/badge_grid.dart`
- Modify: `lib/services/routes.dart` (`static String streaks = '/streaks';` + `GetPage`), `lib/widgets/drawers_widget.dart:24-36` (tap → `Get.toNamed(RouteClass.streaks)`, count from `StreakService.instance.state`)
- Test: `test/streaks_screen_test.dart`

Layout per the spec sketch: flame + `current` + "day streak"; "Longest: N days"; freeze icons with "You earn one every 7 days in a row."; this week's row (written ●, frozen ❄, today unwritten ○, future ·); month grid with ‹ › back through months to the first written month (not past the current month); badge grid of six, each `BadgeArt` at the top earned tier (or the bronze tier greyed with `tier: null`) with the next tier's progress `count / threshold`, phase `Duration(milliseconds: 700 * index)`; tap shows title, description and earned date in a bottom sheet. Empty state: `NibMascot(animation: NibAnimation.idle)` and "Write today to start a streak."

- [ ] **Step 1: Failing widget tests:** shows `23` and `Longest: 41 days` for a given state; frozen day shows the freeze mark; month back button stops at the first month; earned and unearned badge tiles; progress text `23 / 100`; empty state text; drawer line navigates to `/streaks`.
- [ ] **Step 2–4:** run → FAIL; implement; `flutter test test/streaks_screen_test.dart` → PASS.
- [ ] **Step 5:** Commit `feat: streak screen`.

### Task 8: Moment screens and when they show

**Files:**
- Create: `lib/screens/streaks/streak_moment_screen.dart`
- Modify: `lib/services/streak_service.dart` (checks), `lib/services/sync/sync_service.dart` (settle signal), `lib/screens/top_level_wrapper.dart:47` (open check, post-frame), `lib/screens/journal/journal.dart` (`initState`/`dispose`: `editorOpened()`/`editorClosed()`), `lib/screens/rant/rant_page.dart` (same), `lib/services/app_actions.dart` (`newEntryOn`)
- Test: `test/streak_moment_test.dart`

**Interfaces:**
- Consumes: `planMoments`, `StreakMoment` (Task 3), `StreakService` (Task 4), `BadgeArt` (Task 2).
- Produces:
  - `SyncService.settled({Duration timeout = const Duration(seconds: 15)}) → Future<void>`: completes at once if sync is off; otherwise when the first run since `journalOpened()` has finished and none is running, or at the timeout. Reset in `signedOut()`.
  - `StreakService`: `WidgetsBindingObserver`; `Future<void> check({required bool celebrate})`; `void editorOpened()`, `void editorClosed()` (on reaching 0 open editors, waits 500 ms then `check(celebrate: true)`, or runs a check left pending); `Future<void> checkAfterImport()` = `check(celebrate: false)` without the sync wait. Open (wrapper `initState`) and resume: `await SyncService.settled()` then `check(celebrate: false)`. A check is skipped, and kept pending, while editors > 0, `Get.isDialogOpen`, `Get.isBottomSheetOpen`, or a check is already running.
  - `check`: `recompute()`, `planMoments(...)`, `addEarned(newlyEarned)`, `saveMemory`, then push each moment's screen in order, awaiting each.
  - `StreakMomentScreen(StreakMoment moment)` pushed with `fullscreenDialog: true`: Nib per the spec's table (`proud`, `sad`, `celebrate`, `sleepy`, `celebrate`, `starstruck`), title, one line, buttons per the table. Badges screen shows `BadgeArt(size: 160)` per new id; "See badges" goes to `/streaks`.
  - `AppActions.newEntryOn(DateTime day) → Future<void>`: id now in microseconds, timestamp = `day` at now's hour and minute (as the calendar does), `NewEntries.mark`, save, `openEntry(id)`. "Write about Monday" and "Write now" (`AppActions.newEntry`) use these.

- [ ] **Step 1: Failing widget tests** (fake `SyncService` and a temp Hive box, `now` injectable on `StreakService` via `DateTime Function() clock`):
  - open check with sync on waits for `settled`; a day that arrives by sync before it completes is not announced as missed;
  - first run on a journal with history shows nothing and stores badges;
  - after an editor closes with a new milestone and badge, the milestone screen then the badges screen show, in that order, once;
  - with an editor open (two-pane), a due check stays pending and runs when the editor closes;
  - "about to end" shows once on a day at 17:30 and not on a second resume;
  - repair offer button creates an entry dated the missed day and opens it; next check shows "restored";
  - `checkAfterImport` stores new badges without a screen.
- [ ] **Step 2–4:** run → FAIL; implement; `flutter test test/streak_moment_test.dart` → PASS; then the full `flutter test`.
- [ ] **Step 5:** Commit `feat: full-screen streak moments with Nib`.

### Task 9 (art, parallel from Task 3 on): the nest, metals and motion

**Files:**
- Create: `lib/widgets/badges/badge_painter.dart` (nest, metal gradients, sparkles, glint, unearned look)
- Modify: `lib/widgets/badges/badge_art.dart` (real body, same constructor), `NOTICE.md`
- Test: `test/badge_art_test.dart`

**Interfaces:**
- Consumes: `BadgeKind`, `BadgeTier` (Task 2); trinket paths from Task 10 via `Path trinketPath(BadgeKind kind)` and `void paintTrinketDetails(Canvas, Size, BadgeKind, BadgeTier?)` in `lib/widgets/badges/trinkets.dart`. Until Task 10 lands, `trinketPath` returns the pen nib for every kind.
- Produces: the real `BadgeArt`. One `AnimationController` per badge (repeat), started only when `tier != null && animate && !MediaQuery.disableAnimationsOf(context) && TickerMode.valuesOf(context).enabled`; phase offsets the start. Glint: a white band (opacity 0→0.85→0), skewed, clipped to `trinketPath`, crossing in ~1.3 s of a 4.5 s cycle. Twinkle: sparkles scale 0.35→1→0.35 with matching opacity, staggered across a 2.8 s cycle; count 1/2/3 by tier. The nest is drawn below the trinket, same for every kind (mockup in `.superpowers/brainstorm/*/content/badge-motion.html`, option D).

- [ ] **Step 1: Failing tests:** earned badge has a running ticker (`tester.hasRunningAnimations`); unearned has none; `MediaQuery(disableAnimations: true)` has none; `TickerMode(enabled: false)` has none; paints at 48, 80, 160 without exceptions.
- [ ] **Step 2–4:** run → FAIL; implement; `flutter test test/badge_art_test.dart` → PASS.
- [ ] **Step 5:** Commit only these files: `feat: badge art nest, metals and motion`.

### Task 10 (art, parallel): the six trinkets

**Files:**
- Create: `lib/widgets/badges/trinkets.dart` (CC BY-NC-SA header)
- Test: `test/badge_art_test.dart` (extend)

**Interfaces:**
- Produces: `Path trinketPath(BadgeKind kind)` in the unit box (0..1), the metal outline used for fill and glint clip; `void paintTrinketDetails(Canvas canvas, Size size, BadgeKind kind, BadgeTier? tier)` for outline strokes, highlights and non-metal parts in their own colours (lantern flame, ring stone, locket photo; greys when `tier == null`). Trinkets: streak = brass lantern with a flame, entries = fountain pen nib, moods = mood ring with a stone, photos = locket open on a tiny photo, prompts = old key, weekends = pocket watch.

- [ ] **Step 1: Failing tests:** every kind's path is non-empty and inside the unit box (`getBounds()` within 0..1); details paint for every kind × tier and null.
- [ ] **Step 2–4:** run → FAIL; implement; `flutter test test/badge_art_test.dart` → PASS.
- [ ] **Step 5:** Commit `feat: six badge trinkets`. Then show the writer the badge grid on the Pixel_8 emulator before Task 11.

### Task 11: Docs and the emulator check

**Files:**
- Modify: `docs/ROADMAP.md` (3.7 section like 3.5/3.6), `CLAUDE.md` (Key files rows: `streaks.dart`, `badges.dart`, `streak_moments.dart`, `streak_service.dart`, `lib/screens/streaks/`, `lib/widgets/badges/`; the `stats-badges` record in the Sync paragraph), `NOTICE.md` (if Task 9 hasn't)

- [ ] **Step 1:** `flutter analyze` and `flutter test` → no issues, all pass.
- [ ] **Step 2:** On the Pixel_8 emulator (test account in `.env`): streak screen, about-to-end (set the clock past 17:00), a frozen day, a repair and restored, a milestone and a badge after writing, Remove animations on.
- [ ] **Step 3:** Update docs, `graphify update .`, commit `docs: record streaks and badges (phase 3.7)`.
