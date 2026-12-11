# Streaks and badges (Phase 3.7)

Date: 2026-12-11. Status: approved design, ready for a plan.

## Why

The writer asked for streaks and badges "inspired by Duolingo". The goal is a
reason to come back every day, with a little celebration for keeping going,
using Chirp's own look and Nib in place of Duolingo's owl. Duolingo's
mechanics are borrowed. Its look, names and characters are not.

What the app has today:

- `AppData.streak` is recalculated after every save, delete and sync
  (`AppFunctions.getConsecutiveDaysWithEntries`), and shows only as a
  "Streaks: N days" line in the drawer. It counts back from today, so it
  reads 0 until the writer has written today, even in the middle of a long
  run.
- The notification planner has its own count (`streakEndingOn`) for the
  20:00 streak alert (Phase 1.4).
- There are no badges, and nothing records past milestones.
- Nib already has `celebrate`, `proud`, `sad` and `sleepy` animations.

## Goals

1. One streak rule, used everywhere: the drawer, the streak screen, the dialogs
   and the streak notification.
2. **Streak freezes** earned by writing: one for every 7 days in a row, up to 2
   held. A missed day uses one automatically.
3. **Streak repair**: for 2 days after a missed day, writing an entry dated
   that day fills it and brings the streak back.
4. A **streak screen** (`/streaks`, from the drawer's streak line): current
   streak, longest streak, freezes held, this week, a month calendar and the
   badges.
5. **Full-screen moments** with Nib: about to end, a freeze saved it, ended
   but can be repaired, restored, a milestone reached and a badge earned.
6. **Badges** in bronze, silver and gold tiers for real journaling
   milestones. Once earned, a badge is kept forever and syncs.
7. Two synced phones show the same streak and freezes.
8. **Badge art**: each badge is a shiny trinket Nib has collected, sitting in
   a twig nest, with a gentle glint and twinkle once earned. Built alongside
   the code work, in parallel.

## Non-goals

- XP, leagues, leaderboards, friends, or sharing a streak.
- A currency, a shop, or buying freezes.
- Changing when the streak notification fires (Phase 1.4). Only its count
  changes.

## Anti-goals (a failure even if it works)

- **Nagging or guilt.** No more than one "about to end" screen a day, never
  while writing, and the wording stays kind ("Nib saved you a seat", not
  "You're about to lose everything").
- **A streak that drops for no reason**: because of sync timing, a private
  entry, a rant, or the two phones disagreeing.
- **A badge that disappears** after entries are deleted.
- **Interrupting writing.** Celebrations wait until the editor closes.
- **A way to fake a long streak** by backdating entries into old gaps.

## Approaches considered

1. **Worked out from the entries each time (picked).** A pure function walks
   the written days from the first to today and derives the streak, freezes,
   repairs and longest streak. Both phones get the same answer from the same
   entries, so no streak state is synced. Earned badges go into one small
   synced record so they're never lost. Trade-off: changing an old entry's
   date can change today's streak, which is arguably correct.
2. **Stored counters updated each day** in `AppData`. Simpler to write, but it
   drifts between phones and breaks if the app isn't opened on some day or the
   clock changes.
3. **Stored counters synced as a record.** Fixes the drift, but needs merge
   rules for counters (two phones each spending a freeze), which is fiddly.

The writer picked 1.

## The streak rule

All of this lives in a new pure-Dart file, `lib/services/streaks.dart`, in the
style of `mood_stats.dart`, with no Flutter, Hive or GetX imports so it can be
unit-tested with plain lists.

**Input**: the live entries (not tombstoned, not drafts) of every kind,
private ones included, plus the let-go log's times, plus "now".

**A day counts as written** when at least one of these falls on it (the
phone's local calendar date):

- an entry's `timestamp`, provided the entry was **created no earlier than the
  start of that date and no later than the end of the second day after it**.
  The creation time is the entry's id read as microseconds since the epoch;
  every entry the app creates gets one. An id that isn't a plausible creation
  time (a Day One import, a hand-edited file) counts as created on time, since
  those are a real past journal. *Plausible* means a whole number that, read
  as microseconds, falls between 2015-01-01 and one day after now. (My call.)
- a let-go time. A rant let go is still writing that day. (My call.)
- a tea update: the date in an "Add update" heading inside a tea entry. The
  heading is stamped when the writer adds it, so it's always on time. The
  heading pattern moves out of `lib/services/tea.dart` into a pure-Dart helper
  that `streaks.dart` can use. Other edits to old entries don't count. (My
  call.)

So an entry for Monday made on Monday, Tuesday or Wednesday counts. One made
on Thursday or later still saves and shows normally, but doesn't count toward
the streak. That's what stops backfilling old gaps. The lower bound stops the
opposite trick: entries made today but dated ahead, or an old entry moved onto
today with the date picker, don't count. (My call.)

**Entries made before this version** count wherever they're dated, with no
2-day limit. People have always been able to date entries in the past from the
calendar and the date picker, and a streak must not shrink on update. The
limit applies only to entries whose creation time is on or after a fixed
cutoff, `streakRulesStart`, a constant set to the release date in code (not
stored per phone, so two phones agree). (My call.)

**The walk** goes from the first written day to today:

| The day | What happens |
|---|---|
| Written | streak + 1. Days-in-a-row + 1; at every 7th one, earn a freeze if fewer than 2 are held. |
| Not written, before today, streak > 0, a freeze held | Spend a freeze. The day is **frozen**: the streak continues but doesn't grow. Days-in-a-row resets to 0. |
| Not written, before today, otherwise | The streak ends: streak = 0, days-in-a-row = 0. Freezes held stay. |
| Today, not written yet | Nothing yet. The streak carries over from yesterday and is **at risk**. |

Repair needs no rule of its own. A repair entry fills the missed day, and the
next walk finds no gap. If a freeze had covered that day, the freeze is no
longer spent and comes back.

**Output** (`StreakState`):

- `current`: the streak through today, or through yesterday if today isn't
  written yet.
- `longest`: the longest streak ever reached.
- `freezes`: freezes held now (0–2).
- `writtenToday`, and `atRisk` (not written today and `current` ≥ 1).
- `days`: a status for each day in the range (written, frozen, missed), for
  the calendar.
- `repairable`: when the streak ended within the last 2 days, the missed days
  that can still be filled, plus the length the streak had before the gap.
  Repair is offered only when every missed day in the gap is still within its
  window and the streak before the gap was 2 or more. In practice the gap is
  at most 2 days.

Freezes earned and spent are worked out from the whole history. An entry
deleted long ago can change today's count by a freeze; that's accepted.

The old `getConsecutiveDaysWithEntries` and `streakEndingOn` both switch to
this function. `AppData.streak` keeps the `current` value so the drawer line
updates as it does today. The notification planner uses `current` and
`writtenToday`; the alert's wording adds "A freeze will cover today if you
miss it" when one is held. (My call.)

## The streak screen

`/streaks`, opened by tapping the drawer's streak line (`lib/screens/streaks/`).

```
 ←  Streak
        🔥 23
     day streak
   Longest: 41 days
   ❄ ❄  2 freezes. You earn one every 7 days in a row.

   M  T  W  T  F  S  S
   ●  ●  ❄  ●  ●  ○  ·        (● written, ❄ frozen, ○ today not yet, · future)

   ‹ December 2026 ›
   [month grid, same marks]

   Badges
   [🥉 Week one] [🥈 Steady] [  Gold: 23/100 ]
   ...
```

- Written days use a light tint of the theme colour, not a solid fill;
  today's ring keeps the strong colour. (The writer's choice after seeing
  the screen.)
- The month grid can step back through earlier months. Missed days are left
  plain. (My call.)
- With no entries yet, the screen shows Nib `idle` and "Write today to start a
  streak."
- Badges come in a grid: earned tiers in colour with the date earned, the next
  tier greyed with progress ("23 / 100"). Tapping one shows what it's for.

## Full-screen moments

Each is a full-screen route with Nib, a title, one line, and one or two
buttons. Only one shows at a time; if several are due, they show one after
another in the order below.

| Moment | When | Nib | Buttons |
|---|---|---|---|
| **Freeze used** | First check after a frozen day appears that this phone hasn't announced. | `proud` | "Nice" |
| **Repair offer** | The streak ended and is repairable. Once per missed day per phone. | `sad` | "Write about Monday" (opens a new entry dated that day), "Not now" |
| **Restored** | The streak was repairable last check and now isn't broken. | `celebrate` | "Keep going" |
| **About to end** | First check of the day at or after 17:00, not written today, `current` ≥ 2. Once a day per phone. If a freeze is held, says a freeze will cover today. | `sleepy` | "Write now" (new entry), "Later" |
| **Milestone** | `current` reaches 3, 7, 14, 30, 50, 100, 200 or 365, then every further 100. Once per milestone per streak per phone. | `celebrate` | "Keep going" |
| **Badges earned** | One or more badges earned since the last check. One screen lists them all. | `starstruck` | "See badges" (streak screen), "Close" |

**When checks run** (my call): when the app opens or comes back to the
front, and when the editor closes (rant and tea included, after their Keep
sheets). Never while the editor, rant page, camera or a sheet is open, and
never before the journal has loaded or while the biometric lock is showing.

**Wait for sync first** (my call): when sync is on, the open and resume checks
wait for that session's first sync to finish, so a day written on another
phone isn't announced as a frozen or missed day. If sync fails or takes longer
than 15 seconds, the check runs on what the phone has.

**Only writing on this phone celebrates** (my call). Milestones and badges show
only at the check after the editor closes, and only for what that writing
reached. At every other check (open, resume, after sync, import or restore),
newly reached milestones and badges are stored as earned and shown, without a
screen. So a new phone, a reinstall, a zip import or a backup restore never
brings a burst of celebrations. Freeze used, repair offer, restored and about
to end are unaffected.

**Per-phone memory** of what's been shown (milestones, announced frozen days,
the last "about to end" date, repair offers, the last repairable state) lives
in a Hive box `streak_<uid>`, opened and closed with the journal like
`letgo_<uid>`. It isn't synced, so on two phones each moment can show once on
each. That's accepted.

## Badges

Badges are worked out from the same entries as the streak (private ones
included; my call, since a badge only shows a count). Six to start (my call
on the list and numbers; easy to change):

| Badge | Counts | Bronze | Silver | Gold |
|---|---|---|---|---|
| Streak | longest streak, in days | 7 | 30 | 100 |
| Entries | live entries (any kind) | 10 | 100 | 500 |
| Moods | days with a mood | 7 | 30 | 100 |
| Photos | photos across entries | 10 | 100 | 500 |
| Prompts | entries started from a prompt (`promptId`) | 5 | 25 | 100 |
| Weekends | weekends (Sat or Sun) with a written day | 4 | 12 | 52 |

Names and one-line descriptions are left to the builder, in the app's plain,
warm voice.

**Earned badges are kept**: when a tier's count is first reached, its id (for
example `entries-2`) and the time are stored. Lower tiers are earned along
with it. A stored badge is never removed, even if the count later drops.

**Sync**: earned badges sync as one record, `stats-badges`, alongside
`stats-letgo` and built the same way: a map of badge id to earliest earned
time, merged by keeping every id and the earliest time. Older app versions
skip it, as they skip `stats-letgo`. Locally it lives in the same
`streak_<uid>` box, under its own key. Generalising the let-go record code to
handle both is left to the builder.

A badge that arrives by sync from another phone counts as already announced.
The first time the new version runs on a journal that already has history, it
stores every badge already reached and marks every milestone at or below
`current` as shown, without screens. Both follow from "only writing on this
phone celebrates" above.

**Export and clear** (my call): earned badges go in the zip export and come
back on import, next to the let-go log (`letGoExportJson`), so "kept forever"
holds without sync. Clearing the journal wipes them locally, as it wipes the
let-go log; with sync on they come back on the next sync, the same as the
let-go log today.

## Badge art

The writer chose this from mockups (kept in `.superpowers/brainstorm/`, not
committed).

**Concept**: each badge is a shiny thing Nib has found, tucked in a small twig
nest. The nest is the same for every badge; only the trinket changes. The
trinkets (my suggestion, shown to the writer without objection):

| Badge | Trinket |
|---|---|
| Streak | a little brass lantern that keeps a flame going |
| Entries | a fountain pen nib |
| Moods | a mood ring with a stone that shifts colour |
| Photos | a locket that opens on a tiny photo |
| Prompts | an old key |
| Weekends | a pocket watch |

**Drawing**: vector paths in code, in the style of the mood doodles and Nib:
dark brown outline (`#3a2f2a`), round joins, a soft white highlight stroke. No
image files. Licensed CC BY-NC-SA like Nib, and listed in `NOTICE.md`. Files in
`lib/widgets/badges/`.

**Tiers**: the trinket's metal is a diagonal gradient: bronze (light
`#f0b77a` to dark `#7a4a1e`), silver (`#ffffff` to `#6d7884`) or gold
(`#fff3a8` to `#a8760a`). Bronze has 1 sparkle, silver 2, gold 3. Parts that
aren't metal (the ring's stone, the locket's photo, the lantern's flame) keep
their own colours in every tier.

**Dark mode** (the writer's choice): each badge sits on a soft, light,
paper-coloured disc so the dark outline and the greys still read; the art
itself is unchanged. Light mode has no disc. Behind a badge not yet earned
the disc is dimmer, so earned badges stand out in a grid.

**Not yet earned**: the same drawing in greys at about 35% opacity, with no
sparkles, and no motion.

**Motion, once earned** (the writer picked "glint and twinkle"):

- **Glint**: a soft band of light sweeps across the trinket's metal (clipped
  to its shape) in about 1.3 seconds, then rests; it repeats every ~4.5
  seconds.
- **Twinkle**: the sparkles grow from about a third of their size to full and
  fade back, one after another, on a ~2.8-second cycle.
- Each badge in a grid starts at a different offset, so the grid never pulses
  in step.
- **Trinket motion** (the writer asked for it after seeing the art): the
  lantern's flame flickers gently (a small sway and a slight change in height,
  never fully still and never jumpy), and the pocket watch's hands turn
  slowly (the minute hand about one turn a minute, the hour hand in step with
  it). No visible jump when the motion loop repeats.
- All motion stops when the phone's "Remove animations" setting is on
  (`MediaQuery.disableAnimations`), and when the badge is off screen
  (`TickerMode`).

**Sizes**: drawn for a unit box, used at about 80 dp in the streak screen's
grid and about 160 dp on the "Badges earned" screen; it must still read at 48
dp.

**The contract between the two pieces of work** (my call):

```dart
enum BadgeKind { streak, entries, moods, photos, prompts, weekends }
enum BadgeTier { bronze, silver, gold }

/// tier null = not earned yet.
BadgeArt({required BadgeKind kind, BadgeTier? tier,
          double size = 80, bool animate = true,
          Duration phase = Duration.zero})
```

The enums live in the badge-counting code (`lib/services/badges.dart`). The
first step of the build lands these enums and a placeholder `BadgeArt` (a
Material icon in a tier-coloured circle). After that, the art work and the code
work go on in parallel on the same branch, `feat/streaks` (the writer asked for
one branch). They touch no common files except `NOTICE.md`. The writer looks at
the finished art on the emulator before the final review.

## Constraints

- Dates are local calendar days on the phone. Travelling across time zones can
  shift a day; accepted.
- The walk covers at most a few thousand days and runs where the streak is
  recalculated today (after save, delete and sync). Fine on the main isolate.
- No new `JournalModel` or `AppData` fields are needed.
- Nib is CC BY-NC-SA; nothing new is drawn.

## Testing

- Unit tests on `streaks.dart`: plain runs; today unwritten; freeze earned at
  7 and capped at 2; freeze spent and days-in-a-row reset; break with no
  freeze; repair within 2 days and refused on day 3; repair giving a freeze
  back; let-go times; tea updates; entries dated ahead; entries made before
  `streakRulesStart`; non-numeric ids; private entries; longest streak.
- Tests that open, resume and post-sync checks store milestones and badges
  without screens, and that the open check waits for the first sync.
- Export and import tests for earned badges.
- Unit tests on badge counting and the earned-badge merge.
- Notification planner tests updated for the new count.
- Widget tests for the streak screen and the moment queue (which one shows,
  once only).
- A sync engine test for the `stats-badges` record.
- Checked on the Pixel_8 emulator.

## Left to the builder

- Widget structure and the calendar widget (`fl_chart` is the only chart
  dependency; a simple hand-built grid is fine).
- Badge names and descriptions.
- The detailed drawing of each trinket, within the Badge art section.
- Exact wording of each moment, within the anti-goals above.
- How to share the let-go record code with `stats-badges`.
