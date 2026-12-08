# Mood Backgrounds Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A faint wallpaper of line doodles behind the entry editor, chosen and coloured by the entry's mood.

**Architecture:** A pure chooser (`lib/services/backgrounds.dart`) turns an entry and the setting into a `MoodScene` or `null`. A layout function turns a scene and a size into placed doodles. A `CustomPainter` (`lib/widgets/backgrounds/`) strokes them. `Journal` stacks the painter under its body. `AppData.moodBackgrounds` (HiveField 22) and `JournalModel.backgroundId == 'none'` switch it off.

**Tech Stack:** Flutter, GetX, Hive (`hive_generator`), `flutter_test`.

**Spec:** `docs/superpowers/specs/2026-12-08-mood-backgrounds-design.md`

## Global Constraints

- `backgroundId`: `null` = automatic, `'none'` = off for this entry, any other value = automatic and left untouched.
- `AppData.moodBackgrounds`: HiveField **22**, `bool`, `defaultValue: true`. Never edit `.g.dart` by hand; run `dart run build_runner build --delete-conflicting-outputs`.
- Body text keeps ≥ 7:1 contrast over the strongest doodle pixel, every score, light and dark.
- Doodles and layout were redesigned with the user (spec "Doodle sets" and "Layout"): one 360 px tile, repeated; `layoutDoodles(MoodScene scene)` takes no size; `PlacedDoodle.kind` (`DoodleKind.mood|feeling|collection|filler`) replaces `fromFeeling`. Stroke width 1.2. Alpha 0.34 light / 0.26 dark, score 3 uses `onSurface` at 0.14.
- Seed: FNV-1a (32-bit) over the entry id's code units, not `String.hashCode`.
- Draw nothing when `MediaQuery.highContrastOf(context)` is true.
- `lib/widgets/backgrounds/` is CC BY-NC-SA 4.0 like Nib (same header comment as `lib/widgets/nib/nib_mascot.dart`), listed in `NOTICE.md`.
- Format only edited files with `dart format <files>`.

## Review Focus

- Entry with only unknown feeling ids (from a newer version) → no background, no crash. Test in Task 1.
- Zero or tiny size (e.g. during layout or the keyboard opening) → layout returns an empty list, painter doesn't throw. Test in Task 2.
- Mood changed in the editor → background updates without reopening. Test in Task 4.
- Setting off while an entry has `backgroundId == 'none'` → menu item hidden, value kept. Test in Task 4.
- Very tall body (long scroll) → background covers the visible body only and doesn't scroll or repaint with text. Covered by placing it outside the scroll view (Task 4); checked on the emulator.

---

### Task 1: Scene chooser and setting

**Files:**
- Create: `lib/services/backgrounds.dart`
- Modify: `lib/models/app_data_model.dart` (add field 22), regenerate `lib/models/app_data_model.g.dart`
- Test: `test/backgrounds_test.dart`, `test/hive_migration_test.dart`

**Interfaces:**
- Consumes: `moodScore(int?)`, `feelingById(String)`, `Feeling.score` from `lib/services/moods.dart`.
- Produces:
  - `const String backgroundNone = 'none';`
  - `class MoodScene { final int score; final List<String> feelings; final int seed; }` with `==`/`hashCode` over all three (feelings compared element-wise).
  - `MoodScene? moodScene(JournalModel entry, {required bool settingOn})`
  - `int stableSeed(String id)` (FNV-1a 32-bit: offset `0x811c9dc5`, prime `0x01000193`, masked to 32 bits)
  - `AppData.moodBackgrounds` (bool, default true)

- [ ] **Step 1: Write failing tests** in `test/backgrounds_test.dart`:
  - `setting off gives null`: entry mood 4 → `moodScene(e, settingOn: false)` is null.
  - `none gives null`: mood 4, `backgroundId: 'none'` → null.
  - `no mood gives null`: no mood, no feelings → null.
  - `unknown feelings only gives null`: feelings `['zesty']` → null.
  - `unknown backgroundId is automatic`: mood 2, `backgroundId: 'style-x'` → `score == 2`.
  - `score wins over feelings`: mood 2, feelings `['happy']` → `score == 2`, `feelings == ['happy']`.
  - `feelings only uses first known feeling`: feelings `['zesty', 'sad', 'happy']` → `score == 2`, `feelings == ['sad', 'happy']`.
  - `at most three feelings`: five known feelings → `feelings.length == 3`, the first three in stored order.
  - `seed is stable`: `stableSeed('abc') == stableSeed('abc')`, `stableSeed('abc') != stableSeed('abd')`, and `stableSeed('') == 0x811c9dc5`.
  - `scene seed comes from id`: `moodScene(...)!.seed == stableSeed(entry.id!)`.
- [ ] **Step 2: Run** `flutter test test/backgrounds_test.dart` → fails (file missing).
- [ ] **Step 3: Implement** `lib/services/backgrounds.dart` per Interfaces (GPL header like other services; none needed if they have none).
- [ ] **Step 4: Run** `flutter test test/backgrounds_test.dart` → all pass.
- [ ] **Step 5: Add** to `AppData` after field 21:
  ```dart
  /// Draw mood doodles behind entries.
  @HiveField(22, defaultValue: true)
  bool moodBackgrounds = true;
  ```
  Run `dart run build_runner build --delete-conflicting-outputs`.
- [ ] **Step 6: Add test** `AppData without field 22 reads moodBackgrounds as true` to `test/hive_migration_test.dart`, copying the field-21 test with `moodBackgrounds`. Run `flutter test test/hive_migration_test.dart` → pass.
- [ ] **Step 7: Commit** `feat: choose a mood background scene for each entry`.

### Task 2: Doodles and layout

**Files:**
- Create: `lib/widgets/backgrounds/doodles.dart`, `lib/widgets/backgrounds/doodle_layout.dart`
- Test: `test/doodle_layout_test.dart`

**Interfaces:**
- Consumes: `MoodScene` (Task 1).
- Produces:
  - `typedef DoodleBuilder = Path Function();` — each returns a path in a unit box (0..1 × 0..1).
  - `const Map<int, List<DoodleBuilder>> scoreDoodles` (keys 1–5, four each, per the spec table) and `const Map<String, DoodleBuilder> feelingDoodles` (all 17 feeling ids). Top-level functions, so the maps can be `const`.
  - `class PlacedDoodle { final DoodleBuilder doodle; final Offset center; final double size; final double angle; final bool fromFeeling; }`
  - `List<PlacedDoodle> layoutDoodles(MoodScene scene, Size size)`

Layout algorithm (not determined by the signature):
```
rng = Random(scene.seed); cell = 76
for row in 0..ceil(h/cell), col in 0..ceil(w/cell):   // row-major, fixed order
  if rng.nextInt(6) == 0: continue                     // ~1 in 6 empty
  size  = 26 + rng.nextDouble() * 10
  inset = size / 2 + 4
  center = (col*cell + inset + rng.nextDouble()*(cell - 2*inset),
            row*cell + inset + rng.nextDouble()*(cell - 2*inset))
  angle = (rng.nextDouble()*2 - 1) * 20° in radians
  fromFeeling = scene.feelings.isNotEmpty && rng.nextInt(3) == 0
  doodle = fromFeeling ? feelingDoodles[scene.feelings[k++ % n]]
                       : scoreDoodles[scene.score][rng.nextInt(4)]
```
Return `[]` if width or height < 1.

- [ ] **Step 1: Write failing tests** in `test/doodle_layout_test.dart`:
  - `every score has four doodles and every feeling has one`: `scoreDoodles.keys` = {1..5}, each length 4; `feelings.every((f) => feelingDoodles.containsKey(f.id))`.
  - `doodle paths fit the unit box`: for every builder, `path.getBounds()` lies within `Rect.fromLTRB(-0.05, -0.05, 1.05, 1.05)` and is not empty.
  - `same scene and size give same layout`: two calls on `Size(400, 800)` → equal lengths, equal centers/sizes/angles element-wise.
  - `different seeds differ`: centers differ for seeds 1 and 2.
  - `no feelings means no feeling doodles`: all `fromFeeling == false`.
  - `feelings mix in`: scene with `['calm']` on `Size(400, 800)` → some but not all `fromFeeling`.
  - `sizes and angles in range`: every size in [26, 36], every |angle| ≤ 20° in radians.
  - `empty for tiny size`: `Size.zero` and `Size(0.5, 300)` → `[]`.
- [ ] **Step 2: Run** `flutter test test/doodle_layout_test.dart` → fails.
- [ ] **Step 3: Implement** the doodles (stroked shapes; dots as tiny circles are fine) and `layoutDoodles`. Header: the Nib CC BY-NC-SA comment, naming backgrounds.
- [ ] **Step 4: Run** → pass. Run `flutter analyze lib/widgets/backgrounds` → no issues.
- [ ] **Step 5: Commit** `feat: draw mood doodles and lay them out`.

### Task 3: Painter, colours and widget

**Files:**
- Create: `lib/widgets/backgrounds/mood_background.dart`
- Modify: `NOTICE.md` (add `lib/widgets/backgrounds/` to the Nib section's list)
- Test: `test/mood_background_test.dart`

**Interfaces:**
- Consumes: `moodScene`, `MoodScene` (Task 1); `layoutDoodles`, `PlacedDoodle` (Task 2); `moodScore(..).color(brightness)` from moods.dart.
- Produces:
  - `Color doodleStroke(int score, ColorScheme scheme)` — score colour at alpha 0.22, or `scheme.onSurface` at 0.10 for score 3.
  - `class MoodBackground extends StatelessWidget { const MoodBackground({super.key, required this.entry}); final JournalModel entry; }` — reads `appData.value.moodBackgrounds`, returns `SizedBox.shrink()` when the scene is null or high contrast is on, else `ExcludeSemantics(RepaintBoundary(CustomPaint(painter: _DoodlePainter(scene, stroke))))` filling its parent. `_DoodlePainter.shouldRepaint` compares scene and stroke colour. Strokes: width 1.6 (scale the unit path by `size`, so divide width by size), round caps/joins, `PaintingStyle.stroke`.

- [ ] **Step 1: Write failing tests** in `test/mood_background_test.dart`:
  - `text stays at 7:1 over every doodle`: for `Brightness.light` and `.dark`, `scheme = ColorScheme.fromSeed(seedColor: Color(0xFF6750A4), brightness: b)`, for scores 1–5: `bg = Color.alphaBlend(doodleStroke(s, scheme), scheme.surface)`; contrast of `scheme.onSurface` vs `bg` (WCAG formula) ≥ 7.
  - `okay uses onSurface`: `doodleStroke(3, scheme)` equals `scheme.onSurface.withValues(alpha: 0.10)`.
  - `paints for every score and feeling`: pump `MoodBackground` in a 400×800 `MaterialApp` for each score, and for a feelings-only entry per feeling; `tester.takeException()` is null and a `CustomPaint` is found.
  - `nothing when setting off`: `appData.value.moodBackgrounds = false` → no `CustomPaint` descendant of `MoodBackground`.
  - `nothing in high contrast`: wrap in `MediaQuery(data: MediaQueryData(highContrast: true))` → no `CustomPaint` descendant.
- [ ] **Step 2: Run** `flutter test test/mood_background_test.dart` → fails.
- [ ] **Step 3: Implement** `mood_background.dart`; update `NOTICE.md`.
- [ ] **Step 4: Run** → pass. If a contrast case fails, lower that score's alpha and note it in the spec.
- [ ] **Step 5: Commit** `feat: paint mood backgrounds`.

### Task 4: Editor, menu and setting

**Files:**
- Modify: `lib/screens/journal/journal.dart` (body at ~273, menu at ~611–700), `lib/screens/settings/appearance.dart` (Journal section, ~118)
- Test: `test/journal_editor_test.dart`

**Interfaces:**
- Consumes: `MoodBackground` (Task 3), `backgroundNone` (Task 1), `AppData.moodBackgrounds`.
- Produces: menu values `'hideBackground'` / `'showBackground'`.

- [ ] **Step 1: Write failing tests** in `test/journal_editor_test.dart` (reuse its `show` helper and `_FakeEntries`):
  - `shows a mood background behind the editor`: entry e1 with `mood: 4` → `find.byType(MoodBackground)` finds one, with a `CustomPaint` descendant.
  - `background follows a mood change`: e1 with no mood → no `CustomPaint` under `MoodBackground`; set `journalEntriesList[0].mood = 2`, `journalEntriesList.refresh()`, pump → `CustomPaint` present. (If the editor holds its own copy of the entry, drive the change through the same path the mood sheet uses.)
  - `hide background from the menu`: mood 4, open ⋮, tap "Hide background" → the last saved entry has `backgroundId == 'none'` (extend `_FakeEntries` to keep the saved `JournalModel`s), and the menu then offers "Show background".
  - `menu item hidden when setting off`: `appData.value.moodBackgrounds = false`, e1 `backgroundId: 'none'`, open ⋮ → no "Show background" or "Hide background"; `backgroundId` still `'none'`.
- [ ] **Step 2: Run** `flutter test test/journal_editor_test.dart` → new tests fail.
- [ ] **Step 3: Implement**:
  - Scaffold `body:` becomes `Stack(children: [Positioned.fill(child: MoodBackground(entry: entry.value!)), <existing Column>])`.
  - Menu item (only when `appData.value.moodBackgrounds`): text "Hide background" if `backgroundId != 'none'`, else "Show background". On select, set `backgroundId` to `backgroundNone` or `null`, save through `JournalEntriesController.instance.saveEntriesToLocalStorage`, `setState`.
  - Appearance → Journal: `SwitchListTile(secondary: Icon(Icons.wallpaper_outlined), title: Text('Mood backgrounds'), subtitle: Text('Doodles behind each entry, coloured by its mood'), value: appData.value.moodBackgrounds, onChanged: (v) => _save((d) => d.moodBackgrounds = v))`.
- [ ] **Step 4: Run** `flutter test` (whole suite) and `flutter analyze` → all pass, no issues.
- [ ] **Step 5: Commit** `feat: show mood backgrounds in the editor`.

### Task 5: Docs and device check

**Files:**
- Modify: `docs/ROADMAP.md` (3.2 section), `CLAUDE.md` (key files table: `lib/services/backgrounds.dart`, `lib/widgets/backgrounds/`)

- [ ] **Step 1:** Run the app on the Pixel_8 emulator. Check each score in light and dark: the text is easy to read, "okay" is visible, the background stays still while scrolling, the menu toggle and the setting work, and the two-pane layout still works (rotate or resize).
- [ ] **Step 2:** Update the ROADMAP 3.2 entry to "done, tested on Pixel_8 emulator" with a short description, and add the key files to CLAUDE.md.
- [ ] **Step 3:** Run `graphify update .`.
- [ ] **Step 4: Commit** `docs: record mood backgrounds`.
