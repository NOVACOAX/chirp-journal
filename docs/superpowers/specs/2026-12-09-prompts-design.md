# Writing prompts (Phase 3.3) — design

Status: draft for the user's approval, 2026-12-09. Decisions below marked
"user" came from the conversation; "Claude's call" marks the rest.

## Why

Two jobs (user):

1. **Get past the blank page.** When someone opens a new entry and doesn't
   know what to write, a prompt gives them somewhere to start.
2. **Build a habit.** A reason to come back each day, even when nothing big
   happened.

And one wish (user): the prompt should feel in tune with how the writer has
been. After a sad entry, a gratitude prompt; after a great one, something
that savours it. This happens **silently** (user): nothing on screen says
why a prompt was picked, in line with 3.1's rule of never judging the user.

## Goals

- **Today's prompt**: one prompt per day, the same all day on every device,
  leaning towards the writer's recent mood. Shown as a card at the top of
  Home and used as the daily reminder's text. Gone once today's entry is
  written.
- **Blank page**: a new, empty entry suggests a prompt, with shuffle and
  "Use this". Typing makes the suggestion go away.
- **Library**: a "Prompts" item in the side menu lists every prompt by
  topic; tapping one starts an entry from it.
- **The entry remembers its prompt**: shown as a header above the text,
  stored only as `promptId` (user picked this over inserting it into the
  text). The writer's text stays theirs. The header can be removed.
- About 100 original prompts in Nib's voice, written for this app.

## Non-goals

- User-written prompts. The id scheme leaves room.
- Translating prompts (stable ids make it possible later).
- AI-generated prompts (Phase 6).
- Prompt text in search, a "from a prompt" search filter, or prompt stats.
- PDF: 3.4 prints the header when it gets built.
- Rant mode (3.4 in the roadmap order, still waiting on the user's spec).

## Anti-goals

- Nagging. Exactly one daily card; it disappears once the day has an entry;
  it can be switched off. The blank-page suggestion never blocks typing.
- Pointing at the user's mood. No "after a hard day…" wording anywhere.
- Digging into pain. Prompts offered after awful or bad days are gentle and
  never ask the writer to relive the hard thing.
- Touching the writer's text. A prompt is never inserted into the Quill
  document.

## Approaches (decided)

How the prompt sits in the entry (user picked 1):

1. **Header above the entry, stored as `promptId` only.** Writer's text stays
   theirs; removable; search sees only what they wrote. ZIP export already
   writes every field (`JournalModel.toJson`), so the id travels; Chirp only
   imports Day One, never exports to it.
2. Prompt inserted as the first, bold line of the text. Rejected: mixes the
   prompt into the writing and search.

How today's prompt is picked (user picked 1, plus mood):

1. **Worked out from the date**, skipping prompts used recently, within the
   topics the recent mood leans towards. Same on every device, nothing new
   to store or sync, and future days are known, so the 14-day notification
   plan can carry the right text.
2. A remembered rotation. Rejected: new state to sync, devices disagree.
3. Random each day. Rejected: repeats, devices disagree, the reminder text
   and the Home card wouldn't match.

## Design

### Prompts and topics

`lib/services/prompt_library.dart` (Claude's call: CC BY-NC-SA 4.0 like
Nib, since the prompts are written in Nib's voice; listed in `NOTICE.md`):

```dart
enum PromptTopic { gratitude, smallJoys, comfort, noticing, curiosity,
                   people, savouring, lookingAhead, lookingBack }

class Prompt { const Prompt(this.id, this.topic, this.text);
  final String id;      // e.g. 'gratitude-03'. Never rename or reuse.
  final PromptTopic topic;
  final String text; }

const List<Prompt> prompts = [...];   // ~100, about 11 per topic
Prompt? promptById(String? id);
```

- Prompts are short (one or two sentences, under 120 characters), plain,
  warm, and answerable in a few lines. A handful in the `comfort` topic
  follow Nib's rhyme ("One for sorrow, two for joy. Write one hard thing.
  Then find two good ones.").
- `comfort` prompts must not ask the writer to describe what hurt in
  detail; they point at small steadying things.
- The finished list goes to the user for review before merge (as the
  doodles did).

### Mood lean

`lib/services/prompts.dart` (GPL), pure functions:

```dart
enum MoodLean { low, middle, high, none }

MoodLean moodLean(Iterable<JournalModel> entries, DateTime now);
```

- Look at entries that aren't deleted, have `privacyLevel == 0`, and whose
  `timestamp` falls in the 3 days up to `now` (`now - 3 days` to `now`).
- Take the most recent one that has a score, or failing that a known
  feeling (use the first known feeling's score, as `moodColor` does).
- Score 1–2 → `low`, 3 → `middle`, 4–5 → `high`. None found → `none`.

| Lean | Topics |
|---|---|
| low | gratitude, smallJoys, comfort |
| middle | noticing, curiosity, people |
| high | savouring, lookingAhead, people |
| none | every topic |

`lookingBack` is only offered with `none` and in the library (Claude's
call: looking back after a bad day risks rumination; after a good one,
savouring covers it).

### Today's prompt

```dart
Prompt promptForDay(DateTime day, {required MoodLean lean,
                    required Iterable<JournalModel> entries});
```

1. Pool = prompts in the lean's topics, in list order.
2. Remove prompts used (`promptId`) by any entry, deleted or not, in the
   90 days before `day`. If that empties the pool, use the full pool.
3. Index = `(dayNumber * 37) % pool.length`, where `dayNumber` is days since
   2020-01-01 in local time. 37 is prime, so as long as the pool size
   isn't a multiple of 37, consecutive days walk the pool in a spread-out
   order rather than in list order (topics don't clump). Builder: if a pool
   size is a multiple of 37, use 41 instead.

The same inputs always give the same prompt. Because the lean is
re-computed from entries, setting a mood can change today's prompt; that is
intended. Today's prompt is **not** stored anywhere.

### Home card

- A card at the very top of Home (above On This Day and Pinned), shown when
  the setting is on and no entry (not deleted) has a timestamp today.
- Content: Nib (`NibAnimation.thinking`, small, left), a label "Today's
  prompt", the prompt text, and a "Write" button. Tapping the card or the
  button starts an entry from the prompt.
- No shuffle on the card (Claude's call): one prompt a day is the habit;
  shuffle lives on the blank page and the library has the rest.
- Setting: `AppData.showDailyPrompt`, **HiveField 23**, `bool`,
  `defaultValue: true`. Settings → Appearance → Journal: "Daily prompt",
  subtitle "A prompt to write about at the top of Home". (Claude's call: the
  anti-nag rule needs an off switch.)

### Starting an entry from a prompt

One helper used by the Home card, library and notification:

```dart
Future<JournalModel> startEntryFromPrompt(String promptId,
    {required NewEntryButtonType button});
```

In `lib/services/app_actions.dart` beside `newEntry`: creates the entry with
`promptId` set, marks it in `NewEntries`, saves through
`JournalEntriesController`, then opens it the same way `newEntry` does
(`selectedEntryId`), except from the library route, which uses
`openEntry(id)` so back returns to the library. Analytics as `newEntry`.

### Blank page

In `Journal`, when the entry is new (`NewEntries.isNew`), has no
`promptId`, no text and no media, show a suggestion panel at the top of the
body:

- Small Nib (thinking), the prompt text, a shuffle icon button ("Another
  prompt") and a "Use this" text button.
- First suggestion: today's prompt (`promptForDay(now, ...)`). Shuffle
  walks the same lean pool from there (next index, wrapping), then other
  topics once the pool is used up. Shuffles are in memory only.
- "Use this" sets `promptId`, saves, and the panel turns into the header.
- The panel disappears as soon as the entry has text or media. The Quill
  placeholder ("How was your day?") stays as it is.

### Header

When `promptById(entry.promptId)` is not null, `Journal` shows the prompt
text above the editor, in `titleMedium`, `onSurfaceVariant`, with a small
"×" ("Remove prompt"). Removing sets `promptId` to null and saves, with a
snackbar offering Undo. An unknown `promptId` (from a newer version) shows
nothing and is left untouched.

### Library

- Drawer item "Prompts" (icon `Icons.lightbulb_outline`), between Moods and
  the divider. Route `/prompts`, `lib/screens/prompts/prompts_screen.dart`.
- One section per topic, with friendly titles (Gratitude, Small joys,
  Comfort, Noticing, Curiosity, People, Savouring, Looking ahead, Looking
  back). Tapping a prompt starts an entry from it.

### Daily reminder

`planNotifications` gets an optional `String Function(DateTime day)?
dailyPrompt`. When given, the daily reminder for each planned day uses
title "Today's prompt" and the prompt text as body, and the payload
`reminder_new_entry:<promptId>`. The caller computes the lean once from the
current entries and passes `(day) => promptForDay(day, ...)`. Tapping it
starts an entry from that prompt; the plain `reminder_new_entry` payload
still opens a blank entry, so reminders planned by an older build keep
working. Re-planning already happens when the journal changes, so the text
follows mood changes.

### Data

- `JournalModel.promptId` (HiveField 18) already exists, syncs, imports and
  exports. Changes go through `saveEntriesToLocalStorage`, which bumps
  `updatedAt`.
- `AppData.showDailyPrompt` HiveField 23 (new); add the usual migration test.

## Tests

- Library: ids unique; every topic has at least 8 prompts; every text is
  non-empty, under 120 characters; `promptById` finds each and returns null
  for unknown or null.
- `moodLean`: score 1, 2 → low; 3 → middle; 4, 5 → high; feelings-only
  uses the first known feeling's score; entries older than 3 days, deleted,
  or `privacyLevel > 0` are ignored; most recent wins; nothing → none.
- `promptForDay`: same inputs, same prompt; result is in the lean's topics;
  `lookingBack` never offered for low/middle/high; a prompt used 10 days ago
  is skipped, one used 100 days ago may return; if every pool prompt was
  used, it still returns one; consecutive days differ.
- Notification planner: with `dailyPrompt`, the reminder's title, body and
  payload carry the prompt; without it, unchanged.
- Payload parsing: `reminder_new_entry:gratitude-03` starts an entry with
  that `promptId`; unknown id or plain payload → blank entry.
- Widgets: Home card shows today's prompt and hides once an entry exists
  today or the setting is off; tapping it creates an entry with `promptId`.
  Blank page: suggestion shows on a new empty entry, shuffle changes it,
  "Use this" sets `promptId` and shows the header, typing hides it; never on
  a re-opened entry. Header: shows for a known id, nothing for unknown,
  "×" clears it.
- Hive: `AppData` without field 23 reads `showDailyPrompt == true`.

## Left to the builder

Prompt wording (reviewed by the user), card and panel spacing, and the
exact shuffle order across topics after the lean pool runs out.
