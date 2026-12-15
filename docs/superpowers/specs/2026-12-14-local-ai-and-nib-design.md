# Phase 6: local AI and Nib, design

Date: 2026-12-14. Covers all of Phase 6 in one design (user's request, to save
tokens). Reviews: one final whole-branch review at the end, no per-task
reviews (user's request).

## Intent

The user's why, in their words: **"having someone to talk to."** Nib, the
magpie, becomes a companion the writer can talk to by text or voice. Everything
else in Phase 6 exists to make that conversation good (Nib remembers the
journal) or comes almost free from the same pieces (smart search, personas,
gratitude).

What Nib is (my call; the user said "go with what's best"): **a good
listener.** Warm, curious, short replies. Asks one gentle question at a time,
reflects back what it heard, brings up a past entry only when it really helps.
The writer should leave feeling heard and a little lighter, not advised.

## Goals

1. Talk to Nib by text or voice; Nib reacts with its animations; at the end
   Nib offers a summary to save as an entry.
2. Nib remembers: it finds relevant past entries and shows which ones it means.
3. Whistle as a dictation engine (works on Android 9–11 and for languages the
   phone has no offline model for).
4. Smart search: "day at the beach" finds entries by meaning, by photo content
   (Mirage) and by place, and says why each matched.
5. Personas, made only after asking.
6. Nib's tone follows the writer; optional gratitude reminders.
7. Nib in empty states, onboarding and a few other places.

## Non-goals

- Server fallback for phones that can't run the model (later phase; the
  roadmap keeps it as the eventual fallback).
- Nib speaking aloud (text-to-speech). Voice in only. A synthetic voice risks
  feeling wrong for Nib; revisit later.
- Keeping chat transcripts. A chat lives in memory until it ends, like a rant.
- iOS on a real phone (no Apple developer account). iOS gets a simulator build
  check only.

## Anti-goals (a failure even if it works)

- Anything leaving the phone except the model downloads themselves and one
  count (the crisis card appearing, below). No cloud model, no vendor
  telemetry, no analytics of chat or search content.
- Nib acting as a therapist: diagnosing, prescribing, or counselling a crisis.
- Nib lecturing, giving unasked advice, or replying in long paragraphs.
- Nib or search showing vault entries while the vault is locked, or ever
  reading waiting entries (`privacyLevel == 1`) or open drafts.
- A persona created without the writer saying yes.
- Nib mentioning that it adapts its tone to the writer's mood (same rule as
  the prompts' mood lean: silent).
- Journal text on the lock screen (gratitude notifications stay generic).

## Constraints

- Android (minSdk 28, arm64) and iOS; Pixel_8 emulator for testing.
- Model downloads total **≤ 1.2 GB**, only after the user opts in, and AI can be
  switched off entirely (roadmap).
- App is GPL-3.0-or-later: every native library must be GPL-compatible. The
  `cactus` Flutter package is **not** usable (proprietary licence, telemetry on
  by default, no Whistle or Mirage). The Cactus **engine** (`libcactus.a`
  4.0.0), Whistle and Mirage are Apache-2.0.
- Cactus engine holds **one process-global model** (`cactus_load` replaces it;
  no destroy). Its C API: `cactus_load`, `cactus_transcribe`,
  `cactus_stream_transcribe_process/stop`, `cactus_describe`, `cactus_embed`,
  `cactus_last_error`.
- Models are not bundled in the app; they're downloaded, so their licences
  don't touch the app's. Prefer Apache-2.0/MIT models anyway.

## Approaches

| | How | Trade-off |
|---|---|---|
| **A. Cactus for everything** | One FFI binding to `libcactus.a`: chat, embeddings, Whistle, Mirage | One engine, but one model at a time: each voice turn would unload the ~1 GB chat model to load Whistle, then reload it. Chat model format (`-cq`) and prompt format are undocumented. |
| **B. llama.cpp for chat and embeddings, Cactus for Whistle and Mirage** (chosen) | Own thin FFI over llama.cpp's C API (chat model + embedding model held together); own thin FFI over `libcactus.a` for the two tiny models | Two native engines to build, but llama.cpp is mature, MIT, runs any GGUF model, and can hold the chat and embedding models at once. Whistle (17 MB) and Mirage (22 MB) swap in the single Cactus slot in milliseconds. |
| C. MediaPipe / LiteRT with Gemma (flutter_gemma) + Cactus | Google's runtime for chat, Cactus for the small models | Fast on GPU, but Gemma terms of use, fewer model choices, still needs Cactus for Whistle and Mirage. No gain for a chat companion. |

Chosen: **B** (my call; the user handed over the how).

## Design

### 0. Groundwork: the AI runtime

**Native.** One shared library, `libchirp_ai`, built by CMake from:

- llama.cpp, vendored as a git submodule pinned to a release tag (CI checks
  out submodules). Thin C shim exposing only what Dart needs: load model,
  apply chat template, tokenize, decode with a per-token callback (streaming),
  embed, free.
- `libcactus.a` 4.0.0 (android-arm64, ios-arm64, ios-sim-arm64) committed under
  `native/cactus/` with its `LICENSE`, `cactus.h` and the manifest SHA-256s.
  **Cactus telemetry is opted out (user's decision, 2026-12-14):** the shim
  sets `CACTUS_TELEMETRY=0` and `DO_NOT_TRACK=1` in the process environment
  (`setenv`) before the first Cactus call, on both platforms. Before using
  the library, also check its symbols (`nm`/`strings`) for networking
  (sockets, http, curl), and watch the emulator's network traffic during
  the smoke tests: no request may go anywhere but the model downloads. If
  the library has networking code or sends anything, stop and tell the
  user.
- Android: `externalNativeBuild` in `android/app/build.gradle`, arm64-v8a
  only. iOS: a script builds an xcframework that the Runner links; arm64 and
  sim-arm64.
- Dart side: `lib/services/ai/` with `dart:ffi` bindings. All model work runs
  in **one long-lived worker isolate** (`AiWorker`) that owns every native
  handle; the UI talks to it with messages. Chat streams tokens back.
- Cactus slot: `AiWorker` tracks which small model is loaded and swaps
  Whistle/Mirage on demand. Mirage background work pauses while dictation is
  listening.

**Models and tiers.**

| Tier | Models | About | Needs |
|---|---|---|---|
| Light | Whistle, Mirage, embedding model | ~150 MB | arm64, ≥ 4 GB RAM |
| Nib | + chat model | ~1.0 GB more | ≥ 6 GB RAM |

- Chat model: **Qwen3-1.7B, `Qwen3-1.7B-IQ4_XS.gguf` from
  `unsloth/Qwen3-1.7B-GGUF` (1,010 MB, Apache-2.0)**, with thinking off
  (`/no_think`). Q4_K_M (1,107 MB) would push the total over 1.2 GB. Fallback,
  only if the spike shows 1.7B too slow or too heavy on the emulator:
  Qwen3-0.6B (same family and licence, ~400 MB at 4-bit). The spike confirms
  speed, peak RAM and tone before the rest is built (see Builder notes).
- Embedding model: a small multilingual sentence-embedding GGUF under ~130 MB
  with a permissive licence (e.g. multilingual-e5-small). Builder picks and
  records it.
- Total of both tiers must stay ≤ 1.2 GB.
- A model manifest in code: name, Hugging Face URL pinned to a commit hash,
  size, SHA-256, licence. Downloads resume (HTTP range), check the SHA-256,
  default to Wi-Fi only, and live in app support storage (never synced, never
  in ZIP export or backups).
- Light can be on without Nib, so phones that can't run the chat model still
  get Whistle and smart search.

**Device check.** RAM and ABI from a small native call (Android
`ActivityManager.MemoryInfo.totalMem`, iOS `ProcessInfo.physicalMemory`), plus
free storage before a download. A tier the phone can't run is shown greyed
with one plain sentence why.

**Settings › AI** (`/aiSettings`, new screen, linked from Settings):

- **Use on-device AI** master switch, off until the writer opts in. Off
  unloads everything and hides every AI feature (search falls back to word
  search, dictation to the phone's recognizer).
- Per tier: status (not downloaded, downloading n%, ready), size, Download,
  Delete. "Download on mobile data" switch.
- **Nib can read my journal** (on by default once Nib is on): off means Nib
  chats without memory.
- **Nib keeps pages about people** (personas) switch.
- Dictation engine: Automatic / Phone / Chirp (Whistle) (moves the existing
  dictation choice here or links to it).

**Opt-in.** The first tap on anything AI (Talk to Nib, smart search's "Search
by meaning", Whistle) opens a sheet: what runs on the phone, that nothing
leaves it, the download size, that the models come from Hugging Face. Buttons:
Download (Wi-Fi) / Not now.

**Memory use.** The chat model loads when Nib's screen opens and unloads 2
minutes after it closes or when the app goes to the background. The embedding
model and Cactus slot load on demand and unload after idle.

### 1. Nib chat (the heart)

**Getting there.** "Talk to Nib" in the drawer, and as a fourth option in the
+ sheet (Entry / Rant / Tea / Nib). Route `/nib`, full screen over any layout
(like `/rant`).

**Screen.**

```
 ┌─────────────────────────────┐
 │ ←                     Done  │
 │          (Nib, animated)    │
 │                             │
 │  Nib: Hey you. How's today  │
 │       been?                 │
 │           Me: long. work    │
 │           was a lot         │
 │  Nib: Sounds like a heavy   │
 │       one. What made it a   │
 │       lot?                  │
 │       [📖 12 Nov entry]      │
 │                             │
 │ [ Say something…    ] 🎤 ➤  │
 └─────────────────────────────┘
```

- Nib at the top with `NibMascot`. `thinking` while generating. Each reply
  starts with a reaction tag from a fixed list mapped to `NibExpression`
  (`[curious]`, `[happy]`, `[sad]`, `[love]`, `[proud]`, `[surprised]`,
  `[shy]`); the app parses and strips it, falls back to idle when missing or
  unknown.
- Replies stream token by token. Stop button while generating.
- Composer: text field, mic, send. The mic uses the `Dictation` interface
  (Whistle or the phone's). When listening ends (5 s silence, as in the
  editor), the words are sent.
- Opening line: Nib greets first, picking from a few fixed greetings by time
  of day (no model call, so the screen is instant).

**Nib's voice (system prompt).** A magpie who collects shiny moments. Warm,
curious, plain words. 1–3 sentences. At most one question per reply. Reflects
feelings back. No advice unless asked; then gentle and brief. Never diagnoses,
never claims to be human or a therapist. Replies in the writer's language. The
prompt text lives in `lib/services/ai/nib_voice.dart` (CC BY-NC-SA like Nib)
and **the user reviews its wording before merge**.

**Memory (retrieval).** If "Nib can read my journal" is on, before each reply:
embed the writer's last message, take the top 3 entries above a similarity
threshold from the smart-search index (section 3), plus any persona the
message names (section 4). Each goes into the context as a numbered excerpt
with its date (≤ ~120 words each). Nib may cite one as `[1]`; the app turns a
valid citation into an entry chip under the reply (tap → `openEntry(id)`) and
drops invalid ones. Allowed sources: saved entries via `journalEntriesList`
(so vault entries only while unlocked), never waiting entries, drafts or
clips.

**Context.** 4096-token context. Keep the system prompt, the excerpts and as
many recent turns as fit; drop the oldest turns first.

**Ending.** "Done" (or back after at least two writer messages) asks Nib for a
summary written as a journal entry in the writer's voice (first person, 3–6
sentences, no invented facts). A sheet shows it, editable, with **Save** /
**Save in the vault** (when a vault exists) / **Don't save**. Saved as a new
entry with `kind: 'nib'` (no new HiveField), shown with a small "Talked with
Nib" header like the prompt header. The usual new-entry mood ask applies. A
saved summary counts as a written day (it's an entry); a chat alone doesn't.
The transcript is discarded either way.

**When someone is in crisis.** A local check (a small keyword and phrase list
per Whistle language, in `lib/services/ai/care_check.dart`, pure Dart, tested)
on each writer message, plus an instruction in Nib's prompt. When it fires: a
calm card above the composer, "You don't have to go through this alone",
with a button that opens findahelpline.com in the browser and a line to call
local emergency services if in danger. Never blocks the chat. The card also
says Nib is an AI that can't give medical, legal or other advice or contact
anyone. Firebase Analytics gets one event when the card appears,
`nib_care_card_shown`, with no details (the owner's decision, 2026-12-15); the
opt-in sheet says so. Two levels (changed 2026-12-15, after the model told a tester "I
hate myself too"): clear words of danger get a reply written beforehand
(`nibCareReplies`), never the model's; very low or unclear words ("I hate
myself", "cut myself cooking") show the card and Nib replies as usual, without
notes from past entries.

**Not saying the writer's words back.** Small models copy the first person of
the writer's message and of past entries. `nibExamples` (sample exchanges
before the talk) prevents it, `withoutParroting` removes what still slips
through, and the notes go right before the last message so the fixed start of
the prompt is read only once, while the writer types (`warmUp`).

### 2. Whistle dictation

- `WhistleDictation implements Dictation` (`lib/services/dictation.dart`'s
  interface, unchanged).
- Audio: extend the existing `chirp/dictation` native channel with a raw PCM
  mode (16 kHz mono float) — Android `AudioRecord`, iOS `AVAudioEngine` —
  streamed to the worker, which calls `cactus_stream_transcribe_process` for
  partials and `cactus_stream_transcribe_stop` for the final text.
- Languages: Whistle's seven (en, de, fr, es, it, nl, pl).
- **Automatic** engine (default when Light is downloaded): the phone's
  recognizer when it can hear the language offline, otherwise Whistle. This
  gives dictation on Android 9–11, which Phase 4 had to refuse.
- Works in the editor and in Nib chat alike.

### 3. Smart search

**Index** (built on the phone, never synced, in Hive box `ai_index_<uid>`):

- Per entry: embedding of its plain text (Quill → text) plus mood name,
  feelings, labels, people and place name; long entries chunked (~200 words),
  keep the chunk vectors. Stored with the entry's `updatedAt` and the model id,
  so changes and model swaps re-index.
- Per photo and video (by file name): Mirage's short caption and object names,
  plus an embedding of that caption. Videos use their first frame
  (`VideoNative`).
- Built in the worker in small batches: on journal open, after saves (2 s
  debounce, like notifications), and paused while Nib is generating or
  dictation is listening.
- **Vault entries:** their text vectors and photo labels go in a separate box
  `ai_vault_index_<uid>`, encrypted with the vault key (`vault_crypto.dart`),
  loaded on unlock, dropped from memory on lock. They're indexed only while
  the vault is unlocked.

**Query.** The existing word search stays and runs first. When Light is ready,
the query is also embedded and scored against entry chunks (meaning), photo
captions (photo) and place names (place). One ranked list: exact word matches
first, then the rest by best score above a threshold. Each result gets a short
reason line: "Words", "Similar meaning", "Photo: beach, sea", "Place: Diani
Beach". Works offline. Respects `hiddenByVault`.

### 4. Personas

- **Detecting people:** tea entries' `people` field, plus names the chat model
  pulls out of entries in the background (one entry at a time after save, only
  when the Nib tier is downloaded and the phone isn't low on battery).
- **Asking:** after someone appears in 3+ entries, a quiet card (Home, below the
  prompt card; one at a time): "You've written about Sam in 4 entries. Want Nib
  to keep a page about Sam?" **Yes** / **Not now** (asks again after 5 more
  mentions) / **Never for Sam**.
- **Persona page** (`/people`, list in the drawer "People"; `/person` for
  one): name, the writer's own notes (editable), "What your journal says": a
  short summary the chat model writes from non-vault entries mentioning them,
  with entry chips, refreshed when new mentions arrive; the list of entries.
  Rename, edit, delete at any time; delete removes the page and asks never
  again for that name.
- **Nib uses them:** when a chat message names a persona, its notes and
  summary go into the context (section 1).
- **Storage and sync:** Hive box `personas_<uid>`. The writer's choices (name,
  notes, declined names) sync as one record `stats-people` through
  `SyncEngine`, merged person by person (last writer wins, deletions kept),
  like `stats-badges`, so they follow the writer to another phone.
  Summaries aren't synced; each phone writes its own.
- Vault entries never feed a persona summary.

### 5. Tone and gratitude

- **Tone:** a local "style card" from recent entries (typical entry length,
  emoji use, language, formality) and the latest mood goes into Nib's system
  prompt: shorter and gentler on low days, matching the writer's register.
  Never mentioned to the writer.
- **Gratitude reminders:** a new type in Settings › Notifications, off by
  default. At most twice a week at the daily reminder time, on days without
  another Chirp notification. Picks a past entry (30+ days old) with mood
  Good/Great or a gratitude prompt, not in the vault, not a tombstone. Text
  stays generic: "Nib found a shiny moment from 14 March." Tap opens the
  entry. No model needed; planned by `notification_planner.dart`.

### 6. Nib elsewhere

Fixed text, existing `NibMascot` animations, no model calls:

- Empty states: Home with no entries, search with no results, Media, Map,
  People.
- Onboarding: after first sign-in, three short cards with Nib (write, rant,
  talk to Nib), the last one offering the AI opt-in (Not now is fine).
- Prompts card and streak moments where Nib isn't already shown.

## Testing

- Unit tests for the pure parts: reaction-tag parsing, citation parsing and
  stripping, context trimming, care check, ranking and reasons, persona
  thresholds, gratitude picking, model-manifest checks, tier decisions.
- FFI smoke tests (load, short completion, embed, transcribe a WAV fixture,
  describe a JPEG fixture) run on the Pixel_8 emulator (arm64), not in CI.
- iOS: simulator build and a launch.
- Manual on the emulator: full chat with voice, save summary, vault locked and
  unlocked search, persona ask, gratitude notification.

## Docs and release

- ROADMAP Phase 6 updated; CLAUDE.md key files; NOTICE.md lists llama.cpp
  (MIT) and the Cactus engine (Apache-2.0) and the downloaded models with
  their licences.
- New-feature release (minor bump) when the user asks; no data format change
  older versions can't read (`kind: 'nib'` entries show as normal text on
  older versions; `persona-*` records are skipped like other unknown records).

## Builder notes (left to the builder, my calls marked)

- Confirm the chat model (Qwen3-1.7B IQ4_XS) and pick the embedding model,
  by a quick spike on the Pixel_8 emulator: tokens per second, peak RAM, and how 10 fixed test messages read in
  Nib's voice. Record the pick and numbers in the plan. Keep ≤ 1.2 GB total.
- Similarity thresholds and chunk sizes: tune on the emulator's test journal.
- Exact layouts beyond the sketch, onboarding wording, empty-state wording,
  care-check phrase lists (keep them short and conservative; the user reviews
  them with Nib's voice).
- If the Cactus engine's streaming transcription doesn't behave on Android,
  fall back to transcribing each phrase after silence with `cactus_transcribe`.
- My calls in this design: Nib as a listener; no text-to-speech; no chat
  transcripts kept; tiers Light/Nib; `kind: 'nib'`; personas' writer choices
  synced, summaries not; vault index encrypted with the vault key; gratitude
  off by default and generic on the lock screen; server fallback deferred.
