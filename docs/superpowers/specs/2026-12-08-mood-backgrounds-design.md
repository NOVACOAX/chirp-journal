# Mood backgrounds (Phase 3.2) — design

Status: approved by the user on 2026-12-08 (approach and design agreed in conversation).

## Why

The background behind an entry should show how the writer felt when they
wrote it, so re-opening an entry months later brings that day's feeling back.
The mood (score and feelings from Phase 3.1) picks the background. The user
doesn't choose artwork.

## Goals

- Behind the editor, a faint, dense wallpaper of small line doodles, chosen
  and coloured by the entry's mood, in the style of a chat wallpaper.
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
- Noise. The doodles are dense but faint, and static.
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

Designed with the user on 2026-12-08 from a WhatsApp chat wallpaper they
shared as the reference. Smooth (not wobbly), thin round-ended outlines with
inner detail, packed densely. Shapes live in
`lib/widgets/backgrounds/doodles.dart`, each a stroked `Path` in a unit box.

- **Nib's collection** (on every mood): gem, key, button, feather, letter,
  pencil, journal.
- **What each mood brings** (the biggest pieces, so the mood reads first):

| Score | Doodles |
|---|---|
| 5 great | balloon, sun, party hat, curly streamer |
| 4 good | flower, music notes, butterfly, kite |
| 3 okay | cloud, paper plane, potted plant, pebbles |
| 2 bad | rain cloud, umbrella, puddle, wilted flower |
| 1 awful | storm cloud with lightning, inside-out umbrella, crumpled page, snapped pencil |

- **Feelings**, one doodle each:

| Feeling | Doodle | Feeling | Doodle |
|---|---|---|---|
| happy | smiley | tired | moon with "z" |
| excited | firework | bored | hourglass |
| proud | crown | sad | teardrop |
| loved | heart | lonely | one small bird on a wire |
| grateful | gift | anxious | tangled ball of yarn |
| calm | teacup | stressed | ringing alarm clock |
| hopeful | sprout | frustrated | knotted string with "#!" |
| nostalgic | instant photo | angry | steaming kettle |
|  |  | overwhelmed | big wave |

- **Fillers** in the gaps, like the confetti around Nib: dot, dash, ring,
  sparkle, plus, tiny heart.

Nib isn't in the background: Nib is already in the mood chip.

### Layout

The background is one **360 px square tile, repeated**, as in the reference.
It doesn't move when the keyboard opens or the screen rotates, and it is
cheap to draw. `layoutDoodles(scene)` packs it largest first, from
`math.Random(scene.seed)`, rejecting any spot that would touch a doodle
already placed. Distances wrap around the tile's edges, so tiles join
without seams.

| Band | Size (px) | Gap (px) | Mood / feeling / collection |
|---|---|---|---|
| large | 36–44 | 4 | 70 / 30 / 0 |
| medium | 26–32 | 3 | 40 / 25 / 35 |
| small | 16–20 | 3 | 25 / 15 / 60 |
| fillers | 4–7 | 2.5 | fillers only |

Without feelings, the feeling share goes to the mood. Rotation is ±25°.
Feelings take turns in stored order.

### Colour and strength

- Stroke colour: the score's 3.1 colour for the current brightness, at a
  fixed alpha over the surface. Line width 1.2 logical px.
- Alpha: 0.34 in light theme, 0.26 in dark theme for scores 1, 2, 4 and 5.
  Score 3 ("okay") is near-grey and too pale in light theme (`#e6e6e6`), so
  it draws in `colorScheme.onSurface` at 0.14 instead, in both themes.
- These were tuned on review renders. The contrast test below has the final
  say: if a score fails 7:1 body-text contrast against `surface` blended with
  its stroke, lower its alpha.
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
- Layout: the same scene gives the same tile; doodles never overlap, even
  across tile edges; the tile is dense; mood doodles come from the score's
  set; Nib's collection appears on every mood; feeling doodles appear only
  with feelings, and only the entry's own.
- Contrast: for every score in both brightnesses, `onSurface` text over the
  surface blended with the stroke colour at its alpha is ≥ 7:1. Use the
  default light and dark `ColorScheme.fromSeed` surfaces.
- Painting smoke test: every score and every feeling doodle paints without
  throwing (widget test pumping `MoodBackground`).
- Hive: `AppData` without field 22 reads back `moodBackgrounds == true`.

## Left to the builder

Exact doodle paths, the jitter numbers within the ranges above, and the copy
for the menu items if something reads better on screen.
