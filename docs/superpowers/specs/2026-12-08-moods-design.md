# Moods (Phase 3.1) — design

Status: draft for approval, 2026-12-08. Builder check done; answers folded in.

## Why

Chirp is a journal. Moods let the user say how a day felt in one tap and later
see patterns: which weeks were hard, which feelings keep coming back, and which
labels and places go with good or bad days. Moods also feed the rest of
Phase 3: backgrounds are tinted by mood, and the Home cards already have a
`TODO(phase-3)` to use the mood colour. Phase 6 (AI tone, gratitude
notifications) reads them too.

## Goals

- Every entry can have a **score** (1–5) and any number of **feelings** from a
  fixed list. Both are optional and independent: the user can pick feelings
  without a score, or the other way around.
- Picking a mood takes one tap and never blocks writing.
- New entries ask for a mood (can be turned off). Any entry can be given or
  changed a mood from the editor.
- Search can filter by score and by feeling.
- An analytics screen shows the mood calendar, weekly and monthly trends, how
  often each feeling comes up, and which labels and places go with higher or
  lower scores.
- Moods sync, import and export like every other entry field.

## Non-goals

- Custom feelings (user-made). The stored format allows them later.
- Several moods per day as separate check-ins. A mood belongs to an entry.
- Mood reminders or notifications (Phase 6.5).
- Translating feeling names (ids are stable so this can come later).
- Mood-tinted backgrounds (Phase 3.2 uses the colours defined here).

## Anti-goals

- Nagging. The new-entry prompt appears once per new entry, is skipped in one
  tap, and can be turned off. It must never appear on entries being re-opened.
- Colour as the only signal. Every mood colour comes with a face, a word or a
  number. Charts have labels; the calendar has a legend.
- Judging the user. Copy stays neutral ("How did today feel?"), no "you were
  sad 12 times this month" alarm wording.

## Data

### Entry fields

| Field | HiveField | Type | Meaning |
|---|---|---|---|
| `mood` | 15 (exists) | `int?` | 1 awful, 2 bad, 3 okay, 4 good, 5 great. `null` = none. |
| `feelings` | **20 (new)** | `List<String>` (default `[]`) | Feeling ids from the list below, kept in the list's order (highest score first), not the order tapped; ids this build doesn't know stay at the end. So "the first feeling" is the highest-scored one picked. |

- `feelings` goes into `toMap`, `toJson`, `fromJson`, `fromMap`, the Firestore
  read path that already exists next to `labels`, and `journal_import.dart`
  (`_toStringList(json['feelings'])`, unknown ids kept as-is so a newer
  version's feelings survive a round trip).
- Sync needs no change: `SyncRecord` carries `entry.toJson()`, and the server
  only sees ciphertext. An older app version that edits an entry drops
  `feelings` on its write (last writer wins). Accepted: same as `mood` in
  Phase 1, and old versions leave the field alone unless they edit that entry.
- Setting or clearing the mood goes through
  `JournalEntriesController.saveEntriesToLocalStorage`, which bumps
  `updatedAt`, so sync sends it.
- Run `build_runner` after the model change; add a case to
  `test/hive_migration_test.dart` that an entry written without field 20 reads
  back with `feelings == []`.

### App setting

`AppData.askMoodOnNewEntry`, HiveField **21**, `bool`, `defaultValue: true`.
Device-local like the other settings.

### Scores

| Score | Word | Nib face | Light theme | Dark theme |
|---|---|---|---|---|
| 5 | great | `NibExpression.joyful` | `#d0500e` | `#e8692a` |
| 4 | good | `NibExpression.happy` | `#ee9a5c` | `#f7b98a` |
| 3 | okay | `NibExpression.curious` | `#e6e6e6` | `#383838` |
| 2 | bad | `NibExpression.sleepy` | `#7fa9e8` | `#9cc0f2` |
| 1 | awful | `NibExpression.sad` | `#3461c4` | `#4f7fdc` |

A diverging scale: blue (low) → grey (okay) → orange (high). Each arm was
checked with the dataviz validator for monotone lightness, visible steps and
contrast against the light (`#ffffff`) and dark (`#191919`) surfaces. Dark mode
uses its own steps, not an inverted copy. (2026-12-08: the user swapped the dark steps so the strongest colours sit at the extremes: great `#e8692a`, awful `#4f7fdc`.) Text on a mood fill picks black or
white by contrast (helper, not hard-coded per colour).

**Backgrounds stay soft** (user, 2026-12-08: "it shouldn't be shouting").
Anything that fills an area with a mood colour (Home cards, calendar cells,
chips, face circles, the mood row and sheet) uses a tint: the mood colour at
30% over the surface behind it, e.g. great = `#f1cbb7` light / `#57311e` dark,
awful = `#c2d0ed` light / `#293854` dark. Text on a tint uses the normal text
colour (contrast 6.8:1 or better in both themes). Full-strength colour is kept
for small marks only: the list-row dot, the trend line and its dots, feeling
bars, and the outline of a selected face or chip.

### Feelings

Fixed list of 17 ids. Each feeling borrows the colour (not the face) of its
nearest score:

| Score colour | Feeling ids |
|---|---|
| 5 | `happy`, `excited`, `proud`, `loved` |
| 4 | `grateful`, `calm`, `hopeful` |
| 3 | `nostalgic`, `tired`, `bored` |
| 2 | `sad`, `lonely`, `anxious`, `stressed`, `frustrated` |
| 1 | `angry`, `overwhelmed` |

Display names are the id with a capital first letter. Picking a feeling does
not set the score. The order above (score 5 down to 1) is the order they are
shown in.

### Where it lives

`lib/services/moods.dart`: the score and feeling tables, colours per
brightness, labels, faces, and the text-colour helper. Pure Dart apart from
`Color` and `NibExpression`; no GetX.

## Editor

- **Mood button** in the editor's top bar, left of the existing menu. With no
  mood: an outlined face icon. With a score: a small round chip in the score
  colour with the Nib face (close-up, static frame). With only feelings: the
  colour of the first feeling.
- Tapping it opens the **mood sheet** (modal bottom sheet):

  ```
  How did today feel?
  ( 😞 )( 😕 )( 😐 )( 🙂 )( 😄 )     ← five Nib faces, picked one grows
   awful  bad  okay  good  great      and animates; tap again to clear
  ─────────────────────────────
  Feelings
  [Happy][Excited][Proud][Loved][Grateful][Calm][Hopeful]
  [Nostalgic][Tired][Bored][Sad][Lonely][Anxious] …   ← FilterChips, tinted
  ─────────────────────────────
                         [Skip]  [Done]               ← Skip only when prompted
  ```

  Changes save as they are made (no Done needed); Done just closes.
- The chosen score and feelings also show as a small row under the labels row
  that the editor already draws, so they are visible while writing. Tapping it
  opens the sheet.

### New-entry prompt

- When `askMoodOnNewEntry` is on and the user **leaves** an entry that (a) was
  created in this editor session, (b) has text or media, and (c) has no score
  and no feelings, the mood sheet opens with Skip and Done.
- "Created in this session": whatever creates an entry marks it new by
  adding its id to an in-memory set of new entry ids (cleared on sign-out).
  That covers the add button, Calendar's "New entry", `AppActions.newEntry`
  and `AppActions.newMediaEntry` (photo, video and voice quick actions save
  their media before the editor opens, so they must be marked too). The
  editor removes the id once the prompt has been shown or skipped.
- Phone layout: intercept back with `PopScope`, show the sheet, then pop.
- Two-pane layout (no pop when switching entries): show the same picker as an
  inline card at the bottom of the editor as soon as the entry has text and no
  mood, with a close button. Closing it counts as Skip for that entry
  (the id leaves the set of new entry ids).
- Skip asks nothing again for that entry. There is no "never ask" button on the
  sheet; the setting is the off switch. The sheet's footer has a small
  "Turn off in Settings → Journal" hint the first three times it is shown
  (counter in GetStorage).

### Settings

Settings gets a switch "Ask for a mood on new entries" (default on). Put it in
the existing settings page that best fits; if none, add it under Appearance.

## Home and lists

- `home_rows.dart:154`: a card with no photo uses the entry's score colour (or
  first feeling's colour) instead of the theme colour, with the contrast-picked
  text colour. Cards without a mood keep today's colour. Photo cards don't
  change. Colour only, no face: there is no room on the card (user's call).
  The card's semantic label gains "Mood: good".
- `entry_list.dart` rows: a small Nib face (close-up, still) in the mood
  colour before the date, with a semantic label ("Mood: good").

## Search

- `SearchSource` gains `mood` and `feelings`. `SearchFilters` gains
  `Set<int> moods` and `Set<String> feelings`. Matching: if `moods` is not
  empty, the entry's score must be in it; if `feelings` is not empty, the
  entry must have **at least one** of them.
- The search filter row gets a "Mood" chip that opens a small sheet with the
  five faces and the feeling chips (multi-select), reusing the mood sheet's
  widgets.
- Typing a feeling name in search does **not** match by itself (keeps text
  search about text); the filter is the way in.
- Tests in `test/search_index_test.dart`.

## Analytics screen

New route `/moods`, opened from a new "Moods" item in the drawer (between
Streaks and Favorites). Scrollable page, newest data first. All maths in
`lib/services/mood_stats.dart` (pure Dart, fully unit-tested); the screen
only draws.

1. **Range** selector at the top: segmented button Month / Year (default
   Month) with back/forward arrows. Everything below follows it.
2. **Mood calendar.** Month: a 7-column grid of the month's days. Year: 12 small
   month grids. A day's cell is filled with the colour of the **rounded average
   score** of that day's entries; days with no score are outlined only. Tap a
   day to open its entry; if the day has several, a bottom sheet lists them
   (newest first) and tapping one opens it. Legend below: the five
   faces with their colours.
3. **Trend.** `fl_chart` line chart of the weekly average score (Month view:
   daily average) with the y-axis fixed at 1–5 and labelled with the words.
   Gaps where there is no data (no line drawn through empty weeks). Touch
   tooltip shows the period and average. Single series, so no legend.
4. **Feelings.** Horizontal bars (`fl_chart` bar chart or simple rows) of how
   many entries in the range had each feeling, most common first, each bar in
   its feeling colour with the name and count as text beside it. Top 8, rest
   folded into "Other".
5. **What goes with your moods.** Two short lists, "Brighter days" and
   "Harder days": labels and places whose entries average at least 0.5 above
   or below the user's overall average in the range, with at least 3 scored
   entries each. Shows name, average (as face + word) and count. Places group
   by the `address` string as stored. Hidden when nothing qualifies.
6. **Empty state** when the range has no moods: Nib (curious) and "Add a mood
   to an entry to see patterns here."

A table view toggle is not needed: the calendar and lists already carry the
numbers in text, and the trend tooltip gives exact values.

### Opening entries from analytics

Entries open **on top of** the analytics screen, so back returns to the same
range and scroll position (user's call). This brings back a standalone editor
route (`/journal`, commented out in `routes.dart` today) that hosts `Journal`
outside `TopLevelWrapper`, with `entryId` as an argument and
`isTwoPane: false`. The editor's back handling (and the new-entry prompt
hooked into it) must work the same in both hosts. The map (3.6) and PDF
preview will reuse this route.

### Vault entries

The vault (Phase 5) doesn't exist yet: entries have `privacyLevel`, but there is
no unlock. Until then analytics, like Home, uses only entries with
`privacyLevel == 0`. `mood_stats.dart` takes the entry list from the caller, so
nothing in it filters by privacy; the screen passes visible entries, and
Phase 5 will pass hidden ones too while unlocked and show a lock icon on
them (see the Phase 5 roadmap).

### Dependency

Add `fl_chart` (MIT). No other new packages.

## Approaches considered

- **What a mood is.** (a) 1–5 score only: simple trends, loses nuance.
  (b) Named feelings only: expressive, but no ordered "trend". (c) **Both**
  (picked by the user): score for trends and colour, feelings for nuance.
- **When to pick.** (a) Always prompt: most data, adds a step. (b) Button only:
  no friction, sparse data. (c) **Button always plus a prompt on new entries
  behind a setting, on by default** (picked by the user).
- **Feeling colours.** Own colour per feeling vs **nearest score's colour**
  (picked by the user, map approved): keeps the palette at five validated
  colours.
- **Charts.** **`fl_chart`** (picked by the user): tooltips and axes for free.
  Hand-drawn `CustomPaint`: no dependency, about twice the work. The calendar
  is a plain widget grid either way.

## Left to the builder

- Which day weeks start on: Monday. Weekly average = mean of every scored
  entry in the week (not a mean of daily means).
- The prompt's settings hint names wherever the switch actually lands.
- Exact widget split and file names beyond `moods.dart`, `mood_stats.dart` and
  the analytics screen.
- Animation details of the picked face in the sheet.
- Spacing, sizes and typography, following the app's Material 3 theme.

## Testing

- Unit: `moods.dart` tables (every feeling maps to a score, colours exist for
  both brightnesses, contrast helper), `mood_stats.dart` (day averages,
  weekly buckets with gaps, feeling counts with "Other", correlations with the
  0.5 / 3-entry thresholds, empty ranges), search filters, Hive migration,
  JSON round trip with and without `feelings`, import of unknown feeling ids.
- Widget: mood sheet picks/clears a score and toggles feelings; the new-entry
  prompt shows on leaving a new entry with text and not on a re-opened one.
- By hand on Android: pick moods, see Home card colours, filter search, open
  analytics with real data in light and dark mode.
