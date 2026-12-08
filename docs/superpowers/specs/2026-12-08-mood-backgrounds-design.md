# Mood backgrounds (Phase 3.2) — design

Status: approved by the user on 2026-12-08 (approach and design agreed in conversation).

## Why

The background behind an entry should show how the writer felt when they
wrote it, so re-opening an entry months later brings that day's feeling back.
The mood (score and feelings from Phase 3.1) picks the background. The user
doesn't choose artwork.

## Goals

- Behind the editor, a faint wallpaper of small line doodles, chosen and
  coloured by the entry's mood.
- The **score sets the scene**: each score has its own doodle set and uses its
  3.1 colour.
- **Feelings add detail**: each feeling has its own doodle, and an entry's
  feelings are mixed in, so two "good" entries can look different.
- **Feelings but no score**: the first known feeling's score decides the scene
  and colour, as `moodColor` already does.
- **No mood**: no background, just the plain surface it has today.
- One switch in Settings → Appearance turns mood backgrounds on or off for the
  whole journal. Each entry can also be switched off on its own from the
  editor's menu.
- The background updates as soon as the mood changes in the editor.

## Non-goals

- User-picked artwork or styles (option 2 or 3 in the conversation). The data
  leaves room for styles later.
- Backgrounds on Home cards (3.1 already tints them by mood), the Media tab,
  Calendar or Moods screens.
- The "share as image" screen. It keeps its current photos for now.
- Animation.

## Anti-goals

- Hurting legibility. Body text must keep at least 7:1 contrast over the
  strongest doodle pixel, in light and dark themes, for every mood.
- Noise. The doodles stay faint, with gaps between them, and are static.
- A pattern that changes every time the entry is opened. Layout is fixed per
  entry.

## Approaches (decided)

1. **Mood decides, with a switch (picked).** Fully automatic. A journal-wide
   setting and a per-entry "off".
2. Mood decides, plus user-picked styles: more variety, but each style needs
   its own five scenes. Not now.
3. User picks a doodle set and the mood only tints it: works against the goal
   (a beach doodle on a sad day doesn't show sadness). Rejected.

**Drawing (Claude's call, user didn't object):** doodles are drawn in Dart
code on a `Canvas`, like Nib. This keeps them sharp at any size and lets any
colour apply in either theme, with no new package and no asset weight.
Rejected: SVG files plus `flutter_svg` (new dependency, fiddlier recolouring;
a cheap switch later if an illustrator joins), and raster images per mood
(many variants, crude recolouring, bigger app).

## Design

### Data

- `JournalModel.backgroundId` (HiveField 17, already exists and syncs):
  - `null`: automatic (mood background if the setting is on).
  - `'none'`: this entry has its background switched off.
  - Any other value (e.g. a style from a future version): treated as
    automatic, and left as-is.
  Changing it goes through `JournalEntriesController.saveEntriesToLocalStorage`,
  which bumps `updatedAt`, so sync sends it.
- `AppData.moodBackgrounds`, **HiveField 22**, `bool`, `defaultValue: true`.
  Device-local like the other settings. Run `build_runner`; add a case to
  `test/hive_migration_test.dart` that settings written without field 22 read
  back `true`.

### Choosing what to draw

A pure function in `lib/services/backgrounds.dart`:

```dart
MoodScene? moodScene(JournalModel entry, {required bool settingOn});
```

Returns `null` (draw nothing) when the setting is off, when
`backgroundId == 'none'`, or when the entry has neither a known score nor a
known feeling. Otherwise it returns:

- `score`: the entry's score, else the first known feeling's score.
- `feelings`: the entry's known feeling ids, in stored order, at most 3.
  Unknown ids are ignored.
- `seed`: a stable hash of the entry id (not `String.hashCode`, which may
  differ between runs). Use FNV-1a over the code units.

### Doodle sets

Each doodle is a stroked `Path` in a 1×1 box (scaled on paint), with round caps
and joins and no fills, apart from tiny dots. Claude's proposal; the builder
may refine shapes but keeps one set per score and one doodle per feeling.

| Score | Doodles |
|---|---|
| 5 great | sun, four-point sparkle, confetti squiggle, balloon |
| 4 good | flower, music note, swirl, small heart |
| 3 okay | leaf, cloud, circle-dot, wavy line |
| 2 bad | raindrop, cloud with rain, drooping stem, ripple |
| 1 awful | storm cloud, lightning bolt, rain streaks, tangled scribble |

| Feeling | Doodle | Feeling | Doodle |
|---|---|---|---|
| happy | smiley | tired | crescent moon with "z" |
| excited | starburst | bored | clock |
| proud | crown | sad | teardrop |
| loved | heart | lonely | single bird (a "v") |
| grateful | gift box | anxious | spiral |
| calm | teacup | stressed | coil spring |
| hopeful | sprout | frustrated | knot scribble |
| nostalgic | instant photo | angry | flame |
|  |  | overwhelmed | big wave |

Nib isn't in the background (Claude's call): Nib is a full-colour, animated
figure and already appears in the mood chip. A line-art Nib would compete
with the text.

### Layout

- A jittered grid fills the area: cells about 76 logical px square, one doodle
  per cell. Each doodle is offset randomly inside its cell, sized 26–36 px,
  and rotated ±20°. About one cell in six is left empty so it breathes.
- The doodle in each cell comes from the seeded random generator: with
  feelings, 1 in 3 doodles is a feeling doodle (rotating through the entry's
  feelings), the rest come from the score set. Without feelings, all come from
  the score set.
- The random generator is `math.Random(seed)`, so the same entry draws the same layout
  every time on the same screen size.

### Colour and strength

- Stroke colour: the score's 3.1 colour for the current brightness, at a fixed
  alpha, over the surface. Line width 1.6 logical px.
- Alpha: 0.22 for scores 1, 2, 4 and 5. Score 3 ("okay") is near-grey and
  too pale (light `#e6e6e6`), so it draws in `colorScheme.onSurface` at 0.10
  instead.
- These numbers are starting points; the contrast test below decides. If a
  score fails 7:1 body-text contrast against `surface` blended with its stroke,
  lower its alpha.
- With **high contrast** on (`MediaQuery.highContrastOf`), draw nothing.

### Where it shows

- In `Journal` (`lib/screens/journal/journal.dart`), the Scaffold `body`
  becomes a `Stack`: a `Positioned.fill` `MoodBackground` underneath, the
  current `Column` on top. The Scaffold stays transparent; the host
  (`JournalPage`'s `Material`, or the wrapper's pane) still supplies the
  surface. The app bar and bottom bar keep their own colours.
- `MoodBackground` (`lib/widgets/backgrounds/mood_background.dart`) wraps a
  `CustomPaint` in `RepaintBoundary` and `ExcludeSemantics`.
  `shouldRepaint` compares scene, brightness and colours. It sits outside the
  scroll view, so scrolling doesn't repaint it.
- It works in single-pane, two-pane and the standalone `/journal` route,
  because all three use `Journal`.
- It rebuilds when the mood changes from the editor's mood sheet, the inline
  card or the new-entry prompt (they already call `setState` or `onChanged` on
  the editor).

### Controls

- Settings → Appearance → Journal: `SwitchListTile` "Mood backgrounds", with
  the subtitle "Doodles behind each entry, coloured by its mood". Writes
  `AppData.moodBackgrounds`.
- Editor ⋮ menu: "Hide background" when the entry is showing one, or "Show
  background" when `backgroundId == 'none'`. It's shown only while the setting
  is on, and saves through the controller. When the setting is off, the item
  is hidden and `backgroundId` is left alone.

### Licence

The doodle drawings are artwork, like Nib. Put `lib/widgets/backgrounds/`
under the same terms as Nib (CC BY-NC-SA 4.0) with the same header comment,
and list it in `NOTICE.md`. `lib/services/backgrounds.dart` (the choosing
logic) stays GPL.

## Tests

- `moodScene`: setting off → null; `'none'` → null; no mood → null; unknown
  `backgroundId` → automatic; score wins over feelings; feelings-only uses the
  first known feeling's score; unknown feelings ignored; at most 3 feelings.
- Seed: same id → same seed across calls; different ids differ.
- Layout: the same scene and size give the same list of placed doodles. With
  feelings, some placed doodles are feeling doodles; without, none are.
- Contrast: for every score in both brightnesses, `onSurface` text over the
  surface blended with the stroke colour at its alpha is ≥ 7:1. Use the
  default light and dark `ColorScheme.fromSeed` surfaces.
- Painting smoke test: every score and every feeling doodle paints without
  throwing (widget test pumping `MoodBackground`).
- Hive: `AppData` without field 22 reads back `moodBackgrounds == true`.

## Left to the builder

Exact doodle paths, the jitter numbers within the ranges above, and the copy
for the menu items if something reads better on screen.
