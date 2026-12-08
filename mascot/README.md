# Nib — the Chirp Journal mascot

> *The magpie who collects small, shiny moments.*

Open **`character-sheet.html`** in a browser for the full visual sheet (or `character-sheet.png` as one image).

![Nib waving](png/poses/nib-hello.png)

## At a glance

| | |
|---|---|
| **Name** | Nib |
| **Species** | Eurasian magpie (*Pica pica*) |
| **Pronouns** | they / them |
| **Home** | A hedge behind a little stationery shop |
| **Job** | Keeper of shinies, daily chirper |
| **Signature** | A head crest shaped like a fountain-pen nib |
| **Carries** | A matchbook-sized olive journal and a fountain pen |
| **Catchphrase** | “Found any shinies today?” |

## Backstory

Nib grew up in the hedge behind a little stationery shop, and like every magpie, they collected shiny things: bottle caps, foil, one very lost earring.

One autumn the nest got so full it tipped right over. Sorting through the pile, Nib noticed that none of the bottle caps reminded them of anything. What they actually missed were moments: rain drumming on the shop’s awning, a kid laughing at a pigeon, the first warm morning of spring.

You can’t carry a moment in your beak. So Nib fished a broken fountain-pen nib out of the shop’s bin, tucked a scrap of paper into a matchbook, and started writing moments down instead. The nib became their name (and, somehow, the shape of their crest).

Now Nib collects **small shinies**: tiny, everyday moments worth keeping. Once a day they chirp to ask if you found any. They never read your journal. A magpie knows the difference between collecting and taking.

**One for sorrow, two for joy.** Nib lives by the old magpie rhyme: write down one hard thing if you need to, then go looking for two good ones.

## Personality

| Trait | Level | Shows up as |
|---|---|---|
| Curious | ●●●●● | Head tilts, notices tiny details, asks small specific questions |
| Warm | ●●●●● | Celebrates effort, not output |
| Cheeky | ●●●○○ | A little magpie mischief (“I may have borrowed your best sentence.”) |
| Sentimental | ●●●●○ | Hoards memories, loves “on this day” |
| Pushy | ●○○○○ | Almost never. Reminds once, then lets it go |

**Loves:** rain on awnings, the first page of a new notebook, anything that glints, cake crumbs, 6 a.m., good pens.
**Can’t stand:** blank pages that stay blank, losing things (hence backups), being called a crow, “Dear Diary” (too stiff).

## Voice

Short, warm, specific. Nib notices small things and never guilt-trips. “Shiny” is the signature word, so use it once per message at most.

| Moment | Nib says |
|---|---|
| Daily reminder | “Found any shinies today? Even a small one counts.” |
| Entry saved | “Tucked away safe. That one’s a keeper.” |
| 7-day streak | “Seven days of shinies. My nest is getting full.” |
| Missed a day | “Shinies don’t expire. Want to tell me about today?” |
| Empty journal | “Nothing here yet. What’s one thing you noticed today?” |
| On this day | “Look what I found from a year ago…” |
| Backup done | “Flew a copy to your Drive. Your pages are safe.” |
| Sync failed | “Oops, I dropped something. Let’s try that again.” |
| App locked | “Your secrets stay secret. I don’t peek.” |

## Poses (`png/poses/`, `svg/poses/`)

| File | Pose | Use for |
|---|---|---|
| `nib-hello` | Waving | Onboarding, welcome screens, video intros |
| `nib-writing` | Writing in an open journal | Editor tips, “write today” reminders, how-to posts |
| `nib-proud` | Hugging a closed journal | Save confirmations, “you did it” moments |
| `nib-shiny` | Holding up a gold shiny | Memories / on this day, highlights, new features |
| `nib-celebrate` | Wings up, confetti | Streak milestones, launches, announcements |
| `nib-thinking` | Wing to chin, thought bubbles | Writing prompts, loading, “did you know?” |
| `nib-pointing` | Pointing right (flip to point left) | Feature callouts, thumbnails |
| `nib-flying` | Mid-flight | Backups & sync, updates, transitions |
| `nib-love` | Holding a heart | Thank-yous, reviews, community posts |
| `nib-sleeping` | Asleep on the journal | Night mode, quiet hours, “see you tomorrow” |
| `nib-oops` | Worried shrug | Errors, failed sync, offline |
| `nib-peek` | Peeking over a ledge | Empty states, end of lists, sticker corners |

## Expressions (`png/expressions/`, `svg/expressions/`)

Head-and-shoulders crops, `nib-face-{mood}`: **happy** (default), **joyful**, **curious**, **surprised**, **starstruck**, **love**, **wink**, **proud**, **shy**, **sleepy**, **sad**, **determined**.

Every pose and expression comes in two versions:
- `nib-*.png` — plain, for light backgrounds (paper, cream).
- `nib-*-sticker.png` — with a white cut-out outline, for photos, dark mode and olive backgrounds.

All PNGs are 1024 × 1024 with transparent backgrounds. Use the SVGs when you need to scale beyond that.

## Animations (in the app)

Nib is also a Flutter widget, [`lib/widgets/nib/nib_mascot.dart`](../lib/widgets/nib/nib_mascot.dart). It's drawn in code from the same parts as the SVGs, so it's sharp at any size, needs no image assets or extra packages, and animates wings, eyes, beak and props individually. Preview GIFs of every animation are in [`animations/`](animations/).

```dart
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';

// Loops forever.
const NibMascot(animation: NibAnimation.peek, size: 180)

// Plays once, then keeps breathing and blinking in its final pose.
NibMascot(
  animation: NibAnimation.saved,
  onComplete: () => Navigator.of(context).pop(),
)
```

| `NibAnimation` | What Nib does | Default | Use for |
|---|---|---|---|
| `idle` | Neutral resting state: breathes, blinks, glances around | loops | Anywhere Nib just hangs out |
| `hello` | Waves once, then idles | once | Onboarding, sign-in, welcome back |
| `writing` | Writes line after line in the journal | loops | Editor tips, “write today” reminders |
| `saved` | Hops with the journal, happy eyes, sparkles | once | Entry saved |
| `shiny` | Holds up a spinning gold shiny | loops | On this day, highlights |
| `celebrate` | Jumps and flaps, confetti burst | once | Streak milestones |
| `thinking` | Taps chin, thought bubbles pulse | loops | Loading, writing prompts |
| `flying` | Flaps with speed lines | loops | Backup / sync in progress |
| `love` | Hugs a beating heart | loops | Favourites, thank-yous |
| `sleeping` | Sleeps on the journal, Zs drift up | loops | Night mode, quiet hours |
| `oops` | Worried shrug, sweat drop | loops | Errors, offline, failed sync |
| `peek` | Pops up over a ledge, looks around | loops | Empty states |

Options:
- `size` — width and height in logical pixels (default 160; full poses read from 96).
- `repeat` — override looping (e.g. `repeat: true` on `hello` for a welcome screen that keeps waving).
- `sticker` — white cut-out outline. Defaults to on in dark theme so the black plumage stays visible.
- `onComplete` — called when a one-shot animation finishes.
- Respects the system **reduce motion** setting: shows a still pose and still calls `onComplete`.

### Expressions

Every facial expression is also an animation: full body by default, with the wings and tail joining in. They all loop; pass `repeat: false` to play once.

```dart
const NibMascot.expression(NibExpression.curious, size: 140)

// head-and-shoulders crop for avatars, notifications and reactions (works down to 40px)
const NibMascot.expression(NibExpression.wink, closeUp: true, size: 40)
```

| `NibExpression` | What Nib does | Preview |
|---|---|---|
| `happy` | Cheerful bop: sways on the beat, bounces, flaps, wags, squint-smiles with a chirp | `nib-face-happy.gif` |
| `joyful` | Giggles: squinty eyes, chirping beak, flapping wings, little bounces | `nib-face-joyful.gif` |
| `curious` | Tilts in, one eye goes wide, a question mark bobs; pupils dart | `nib-face-curious.gif` |
| `surprised` | Jolts upright: wide eyes, “o” beak, crest up, wings thrown out, `!!` | `nib-face-surprised.gif` |
| `starstruck` | Pulsing star eyes, fluttering wings, twinkling sparkles | `nib-face-starstruck.gif` |
| `love` | Beating heart eyes, hugs itself, hearts float up | `nib-face-love.gif` |
| `wink` | Winks with a chirp and a wing flourish | `nib-face-wink.gif` |
| `proud` | Chin up, eyes closed, wings on hips, a little puff | `nib-face-proud.gif` |
| `shy` | Looks down and away, sneaks a glance at you, wings tucked | `nib-face-shy.gif` |
| `sleepy` | Eyelids droop, nods off, jerks awake | `nib-face-sleepy.gif` |
| `sad` | Sad eyes, drooping tail, a tear wells up and rolls down | `nib-face-sad.gif` |
| `determined` | Narrowed eyes, two firm nods, wings ready | `nib-face-determined.gif` |

### Transitions and chaining

Every switch blends smoothly from wherever Nib is (about a third of a second): wings and body ease into the new pose, props cross-fade, and a change of eyes (open → hearts, say) hides behind a blink. Changing the widget's `animation` / `expression` blends too. To chain motions from code, give the widget a `NibController`:

```dart
final nib = NibController();
NibMascot(controller: nib)                        // starts idle

// React and come back: plays once, then returns to whatever was playing.
nib.react(NibAnimation.celebrate);

// Step by step — each play returns a Future.
await nib.play(NibAnimation.celebrate);           // one-shot: completes at the end
await nib.play(NibAnimation.idle, cycles: 1);     // loop: completes after 1 cycle
nib.play(NibExpression.happy);                    // loops until the next play

// Or in one call (loops in the middle play one cycle; the last keeps going).
nib.sequence([NibAnimation.celebrate, NibAnimation.idle, NibExpression.happy]);

// Or chain a single step.
nib.play(NibAnimation.saved, then: NibExpression.proud);
```

- `play(motion, {repeat, cycles, duration, then})` — `cycles` / `duration` limit a loop (it finishes the current cycle); `then` plays next automatically.
- A new `play` interrupts whatever is running, including a `sequence`; the interrupted future completes.
- One-shots without `then` hold their last pose, still breathing and blinking.
- `nib.current` is the motion playing now.

Preview: `animations/nib-transition-demo.gif` (idle → celebrate → idle → happy), recorded from the live widget.

To regenerate the GIFs after changing an animation:

```bash
NIB_FRAMES_DIR=/tmp/nib-frames flutter test test/nib_mascot_test.dart --name export
python3 mascot/src/export_gifs.py /tmp/nib-frames
```

## Palette

| Name | Hex | Used for |
|---|---|---|
| Ink | `#1E2010` | Outlines, text |
| Plumage | `#2C301C` | Head, wings, tail |
| Sheen | `#4A7268` | Wingtips, crown highlight |
| Paper | `#FDFCFB` | Belly, eyes (= splash background) |
| Cream | `#ECE2D2` | Beak, pages (= launcher icon background) |
| Olive | `#434B24` | Journal, brand fields (= icon disc) |
| Cheek | `#C9877C` | Blush |
| Shiny gold | `#D9A441` | Treasures, sparkles |
| Rose | `#D9645F` | Hearts, ribbon |

## On-model checklist

A drawing of Nib must keep all of these:
1. **Nib crest** — pen-nib shaped, with the slit.
2. **Head sheen** — one teal highlight on the crown.
3. **White shoulder patches** on both wings.
4. **Teal wingtips** (wing tips double as hands).
5. **Big glossy eyes** with at least one white catchlight.
6. **Rosy cheeks**, borrowed from the app icon’s bird.
7. **Small cream beak** — opens to talk, never grins.
8. **White belly**, like a fresh page.

Proportions: the body is a soft egg about 1 : 1.25 (wide : tall), with head and body as one shape. Outline weight is 1/40 of the body height and stays the same in every pose.

## Rules

**Do**
- Use the sticker version on photos, dark mode and olive backgrounds.
- Give Nib real app things to hold: the journal, the pen, a shiny memory.
- Flip Nib horizontally to face your headline.
- Use face crops below 64 px; full poses read from 96 px up.

**Don’t**
- Recolour the plumage, stretch, squash or drop the outline.
- Show Nib reading or peeking at someone’s entries.
- Use Nib to shame a missed day or a broken streak.
- Show more than one Nib, except for “two for joy” moments.

## Regenerating / adding poses

Everything is drawn in code from one set of shared parts, so new art stays on-model.

```bash
python3 mascot/src/build.py          # SVGs + character-sheet.html
python3 mascot/src/build.py --png    # + all PNGs, examples and the sheet image (needs Google Chrome; Pillow optional)
```

- `src/build.py` — the palette, the parts (body, crest, wings, tail, eyes, beak, props) and every pose/expression. To add a pose, write a `pose_*` function and add it to `POSES`.
- `src/sheet.py` — the character sheet page and the example social images.

## Using Nib in the Flutter app

The app already bundles `.assets/images/`. Copy the PNGs you need there, for example:

```bash
cp mascot/png/poses/nib-peek.png .assets/images/
```

Then use them with `Image.asset('.assets/images/nib-peek.png')`, for example in empty states, the lock screen, or backup confirmations.

## License

Nib's artwork in this folder, and the code that draws Nib in
`lib/widgets/nib/`, are licensed under
[CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/):
no commercial use. Credit it as "Nib the magpie by the Chirp Journal
authors". The name "Nib" and using Nib as an app's icon, logo or brand
aren't licensed. See
[NOTICE.md](../NOTICE.md).
