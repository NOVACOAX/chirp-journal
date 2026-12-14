# Local AI and Nib Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task (user's choice: inline, no per-task reviews, one whole-branch review at the end). Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Nib becomes someone to talk to (text and voice, remembers the
journal), plus Whistle dictation, smart search, personas, tone, gratitude and
Nib in more places, all on the phone.

**Architecture:** One native library `libchirp_ai` (llama.cpp for the chat
and embedding models, the Cactus engine `libcactus.a` 4.0.0 for Whistle and
Mirage) behind `dart:ffi`, owned by one worker isolate (`AiWorker`). Dart
services in `lib/services/ai/` sit on top: model downloads, the chat, the
index, personas. UI in `lib/screens/nib/`, `lib/screens/people/`,
`lib/screens/settings/ai_settings.dart`.

**Tech Stack:** Flutter/Dart, GetX, Hive, dart:ffi, llama.cpp (MIT, git
submodule), Cactus engine 4.0.0 (Apache-2.0), CMake/NDK 27, Xcode
xcframework, dio (downloads).

**Spec:** `docs/superpowers/specs/2026-12-14-local-ai-and-nib-design.md`

## Global Constraints

- Branch `feat/local-ai` off `main`. Commit after each task. No
  Co-Authored-By trailers (user rule).
- Nothing leaves the phone but the model downloads. Cactus telemetry off:
  `setenv("CACTUS_TELEMETRY","0",1)` and `setenv("DO_NOT_TRACK","1",1)` in the
  native shim before the first Cactus call.
- Downloads total ≤ 1.2 GB. Chat model `Qwen3-1.7B-IQ4_XS.gguf` from
  `unsloth/Qwen3-1.7B-GGUF` (1,010 MB, Apache-2.0), thinking off with
  `/no_think`. Fallback Qwen3-0.6B only if Task 1 shows 1.7B too slow/heavy.
- Tiers: Light = Whistle + Mirage + embedding model (~150 MB, arm64, ≥ 4 GB
  RAM). Nib = + chat model (≥ 6 GB RAM).
- AI is off until the writer opts in; switching it off unloads everything and
  hides every AI feature.
- Vault: AI sees vault entries only while unlocked; never waiting entries
  (`privacyLevel == 1`), drafts or clips. Read entries through
  `journalEntriesList` / `findEntry`, never `allJournalEntries` raw.
- Nib never mentions tone or mood adaptation. Gratitude notifications never
  show journal text.
- `kind: 'nib'` entries need no new HiveField. No `.g.dart` hand edits.
- Format only files you create or own (`dart format <file>`).
- Flutter is at `~/develop/flutter/bin` (not on PATH). Test on the Pixel_8
  emulator. `flutter test` on a phone uninstalls the app: ask first.
- Run `graphify update .` after code changes.

## Review Focus

1. **The chat model fails to load or the OS kills it** (low RAM, corrupt
   file): Nib's screen shows "Nib needs a rest, try again later", the app
   doesn't crash, the model is unloaded. Test: Task 3
   `load failure becomes AiState.error and frees the slot`.
2. **A download is cut off, the file's hash is wrong, or storage is full**:
   resume from the byte reached; a bad hash deletes the file and reports it;
   nothing half-downloaded is ever loaded. Tests: Task 2.
3. **The vault locks during a chat or while indexing**: vault excerpts leave
   Nib's context, cited vault chips disappear, the vault index is dropped from
   memory. Test: Task 10 `locking drops vault excerpts and chips`.
4. **AI is switched off, or the writer signs out, while a download or index
   run is going**: it stops, partial files are removed (switch-off) or kept
   for resume (sign-out), nothing stays loaded. Tests: Task 3 and Task 4.
5. **A big journal (thousands of entries) or entries with no text (photo
   only)**: indexing runs in batches without janking the UI; photo-only
   entries are found by their captions. Tests: Task 8.

---

### Task 1: Native library and spike

**Files:**
- Create: `native/CMakeLists.txt`, `native/chirp_ai.c`, `native/chirp_ai.h`
- Create: `native/cactus/{android-arm64,ios-arm64,ios-sim-arm64}/libcactus.a`, `native/cactus/cactus.h`, `native/cactus/LICENSE`, `native/cactus/manifest.json` (from `huggingface.co/Cactus-Compute/cactus/tree/main/releases/4.0.0`, SHA-256 checked against the manifest)
- Create: `native/llama.cpp` (git submodule, pinned to a release tag)
- Create: `scripts/build_ios_ai.sh` (builds `ios/Frameworks/ChirpAI.xcframework`)
- Modify: `android/app/build.gradle` (externalNativeBuild → `native/CMakeLists.txt`, `abiFilters 'arm64-v8a'`), `ios/Runner.xcodeproj` (link the xcframework), `.github/workflows/*.yml` (`submodules: recursive`)
- Create: `lib/services/ai/ai_native.dart` (FFI bindings)
- Test: `integration_test/ai_native_test.dart`; fixtures `integration_test/fixtures/hello.wav` (16 kHz mono, "hello Nib"), `integration_test/fixtures/beach.jpg`

**Interfaces:**
- Produces (C, `chirp_ai.h`):
  `int chirp_llm_load(const char* path, int n_ctx, int n_threads)` (handle ≥ 0),
  `int chirp_llm_chat(int h, const char* messages_json, int max_tokens, void (*on_token)(const char*, void*), void* user)`,
  `void chirp_llm_stop(int h)`, `void chirp_llm_free(int h)`,
  `int chirp_embed_load(const char* path)`, `int chirp_embed(int h, const char* text, float* out, int cap)` (returns dims),
  `int chirp_cactus_load(const char* path)` (reads file, calls `cactus_load`; sets the telemetry env first),
  `int chirp_transcribe(const float* pcm, int n, const char* lang, char* out, int cap)`,
  `int chirp_stream_transcribe(const float* pcm, int n, const char* lang, char* out, int cap)`, `int chirp_stream_stop(char* out, int cap)`,
  `int chirp_describe(const unsigned char* rgb, int w, int h, char* out, int cap)`,
  `const char* chirp_last_error(void)`.
  `messages_json` is `[{"role":"system|user|assistant","content":"…"}]`; the shim applies the model's own chat template (`llama_chat_apply_template`).
- Produces (Dart): `class AiNative` with one method per C function, Dart types (`Future`s are added in Task 3, not here).

- [ ] **Step 1: Telemetry check.** `nm -g` and `strings` on each `libcactus.a`; grep for `socket|connect|curl|http|https|getaddrinfo`. Expected: no hits. If any hit: stop and tell the user before going on.
- [ ] **Step 2: Write the smoke test** `ai_native_test.dart`: loads Qwen3-1.7B IQ4_XS and the embedding model from `getApplicationSupportDirectory()/models/` (pushed with `adb push` for the spike), asserts: chat of `[system: "Reply in one short sentence.", user: "Say hi /no_think"]` streams ≥ 1 token and returns ≥ 0; `chirp_embed` returns dims > 0 and the vectors for "day at the beach" and "swam in the sea" have cosine > the pair "day at the beach" / "tax return"; Whistle transcribes `hello.wav` to text containing "hello"; Mirage describes `beach.jpg` to text containing "beach" or "sea" or "sand".
- [ ] **Step 3: Build** for Android (`flutter build apk --debug`) and iOS sim (`scripts/build_ios_ai.sh && flutter build ios --simulator --debug`). Expected: both build.
- [ ] **Step 4: Run the smoke test on Pixel_8** (`flutter test integration_test/ai_native_test.dart -d emulator-5554`; the emulator, not a phone). Expected: PASS. While it runs, watch traffic (`adb shell dumpsys netstats` before/after, or the emulator's proxy log): no requests.
- [ ] **Step 5: Spike numbers.** Pick the embedding model (multilingual-e5-small GGUF or similar, ≤ ~130 MB, MIT/Apache). Record in this plan under "Spike results": chat tokens/s, time to first token, peak RAM (`dumpsys meminfo`), embedding dims and ms per entry, Whistle and Mirage ms, and Nib's reply to 10 fixed test messages (list them in the results; use the system prompt draft from Task 5). If 1.7B is under 6 tok/s or peak RAM > 2.5 GB, switch to Qwen3-0.6B and say so to the user.
- [ ] **Step 6: Commit** `feat: native AI library (llama.cpp + Cactus engine)`.

### Task 2: Model manifest, device check, downloads

**Files:**
- Create: `lib/services/ai/ai_models.dart`, `lib/services/ai/model_downloader.dart`, `lib/services/ai/device_check.dart`
- Modify: `android/app/src/main/kotlin/.../MainActivity.kt` and `ios/Runner/AppDelegate.swift` (channel `chirp/device`: `totalRam` → int bytes, `freeStorage` → int bytes)
- Test: `test/ai_models_test.dart`, `test/model_downloader_test.dart`

**Interfaces:**
- Produces: `enum AiTier { light, nib }`;
  `class AiModel { final String id, fileName, url, sha256, licence; final int bytes; final AiTier tier; }`;
  `const List<AiModel> aiModels` (whistle, mirage, embed, chat; URLs pinned to a commit hash);
  `int tierBytes(AiTier t)` (light alone; nib = light + chat);
  `enum TierSupport { ok, needsArm64, needsRam, needsStorage }`;
  `TierSupport tierSupport(AiTier t, {required int ramBytes, required bool arm64, required int freeBytes})`;
  `class ModelDownloader { Stream<DownloadProgress> download(AiModel m, {required bool allowMobile}); Future<void> cancel(AiModel m, {bool deletePartial = false}); Future<bool> isReady(AiModel m); Future<void> delete(AiModel m); }`;
  `class DownloadProgress { final int received, total; final DownloadError? error; bool get done; }`;
  `enum DownloadError { hashMismatch, noSpace, network, mobileDataOff }`.
  Files live in `<support>/models/<fileName>`, partials as `<fileName>.part`.

- [ ] **Step 1: Write failing tests:** `light tier stays under 1.2 GB with nib` (`tierBytes(AiTier.nib) <= 1200000000`); `nib needs 6 GB` (`tierSupport(nib, ramBytes: 5.5e9…) == needsRam`, 6 GB → ok); `light needs 4 GB`; `no arm64 → needsArm64`; `storage short by 1 byte → needsStorage`; downloader with a fake dio adapter: `resumes from the .part length` (sends `Range: bytes=<len>-`), `hash mismatch deletes the file and reports hashMismatch`, `isReady false while .part exists`, `cancel(deletePartial: true) removes the .part`, `mobile data refused when allowMobile is false`.
- [ ] **Step 2: Run** `flutter test test/ai_models_test.dart test/model_downloader_test.dart` → FAIL.
- [ ] **Step 3: Implement.** SHA-256 streamed while writing (`crypto`). Connectivity check through the existing channel or `dio` error; keep it a constructor-injected `Future<bool> Function() onWifi` for tests.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat: AI model manifest, device check and downloads`.

### Task 3: AiWorker and AiService

**Files:**
- Create: `lib/services/ai/ai_worker.dart` (isolate side), `lib/services/ai/ai_service.dart` (UI side, GetX service)
- Modify: `lib/services/controllers.dart` (`UserController` sign-out → `AiService.instance.shutDown()`)
- Test: `test/ai_service_test.dart` (with `FakeAiBackend` implementing the same message protocol in-process)

**Interfaces:**
- Consumes: `AiNative` (Task 1), `aiModels`, `ModelDownloader` (Task 2).
- Produces: `enum AiState { off, notDownloaded, ready, loading, busy, error }`;
  `class AiService extends GetxService { static AiService instance; final Rx<AiState> chatState; Stream<String> chat(List<ChatMessage> messages, {int maxTokens = 256}); Future<void> stopChat(); Future<List<double>?> embed(String text); Future<String?> transcribe(Float32List pcm, String lang); Future<String?> streamTranscribe(Float32List pcm, String lang); Future<String?> streamStop(); Future<MediaCaption?> describe(Uint8List rgb, int w, int h); Future<void> unloadChat(); Future<void> shutDown(); }`;
  `class ChatMessage { final String role, content; }`;
  `class MediaCaption { final String caption; final List<String> objects; }`.
  Chat model unloads 2 min after the last `chat` call and on `AppLifecycleState.paused`; embed/cactus after 1 min idle. Cactus slot swaps Whistle/Mirage on demand; `describe` waits while a transcription is running.

- [ ] **Step 1: Failing tests:** `chat streams tokens in order`; `load failure becomes AiState.error and frees the slot`; `describe waits for an active transcription`; `unloads chat after 2 minutes idle` (fake clock); `shutDown during a chat ends the stream and unloads`; `nothing loads while AI is off` (`AiSettings.enabled == false` → `chat` throws `AiOff`).
- [ ] **Step 2: Run** → FAIL. **Step 3: Implement.** **Step 4: Run** → PASS.
- [ ] **Step 5: Commit** `feat: AI worker isolate and service`.

### Task 4: Settings › AI and opt-in

**Files:**
- Create: `lib/services/ai/ai_settings.dart`, `lib/screens/settings/ai_settings.dart`, `lib/widgets/ai/ai_opt_in_sheet.dart`
- Modify: `lib/services/routes.dart` (`/aiSettings`), `lib/screens/settings/settings.dart` (AI tile), `lib/screens/settings/dictation_settings.dart` (engine choice, Task 7 fills it)
- Test: `test/ai_settings_test.dart`

**Interfaces:**
- Produces: `abstract final class AiSettings { static bool enabled; static bool nibReadsJournal (default true); static bool personas (default true); static bool mobileData (default false); static DictationEngine dictationEngine (default automatic); static void useMemoryStore(); }` (GetStorage, like `DictationSettings`);
  `Future<bool> ensureAi(BuildContext context, AiTier tier)` — shows the opt-in sheet when the tier isn't ready, starts the download, returns true only when ready.
- Copy (fixed): sheet title "Nib runs on your phone"; body "Everything Nib and smart search do stays on this phone. Chirp downloads the models once from Hugging Face (<size>). Nothing you write is sent anywhere."; buttons "Download on Wi-Fi" / "Not now".

- [ ] **Step 1: Failing tests:** `switching AI off cancels downloads, deletes partials and unloads` (fakes); `tier the phone can't run shows its reason` (widget test: "Needs 6 GB of memory"); `ensureAi returns false on Not now`.
- [ ] **Step 2–4:** run FAIL → implement → run PASS.
- [ ] **Step 5: Commit** `feat: AI settings and opt-in`.

### Task 5: Nib's voice and chat rules (pure Dart)

**Files:**
- Create: `lib/services/ai/nib_voice.dart` (CC BY-NC-SA header like `nib_rhymes.dart`), `lib/services/ai/nib_reply.dart`, `lib/services/ai/care_check.dart`, `lib/services/ai/chat_context.dart`
- Test: `test/nib_reply_test.dart`, `test/care_check_test.dart`, `test/chat_context_test.dart`

**Interfaces:**
- Produces:
  `String nibSystemPrompt({required StyleCard style, int? latestMood})` (StyleCard from Task 12; until then pass `StyleCard.neutral`);
  `const nibGreetings` (morning/afternoon/evening/night, 3 each) and `String nibGreeting(DateTime now, Random r)`;
  `enum NibReaction { curious, happy, sad, love, proud, surprised, shy }` → `NibExpression` map;
  `ParsedReply parseReply(String raw, int excerptCount)` → `class ParsedReply { NibReaction? reaction; String text; List<int> citations; }` (strips a leading `[tag]`, turns `[n]` with 1 ≤ n ≤ excerptCount into citations and removes them from text, drops other `[n]`);
  `bool needsCare(String message, String lang)`;
  `class Excerpt { final String entryId; final DateTime date; final String text; }`;
  `List<ChatMessage> buildContext({required String system, required List<Excerpt> excerpts, required List<ChatMessage> turns, int budgetTokens = 3800, int Function(String) countTokens = roughTokens})` (system + numbered excerpts first, then newest turns that fit; oldest dropped);
  `String summaryRequest()` (the instruction for the end summary: first person, 3–6 sentences, no invented facts, the writer's language).
- System prompt content (spec): magpie who collects shiny moments; warm, curious, plain words; 1–3 sentences; at most one question; reflect feelings; no advice unless asked; never diagnose, never claim to be human or a therapist; reply in the writer's language; start each reply with one tag from the list; cite an excerpt only as `[n]` and only when it truly helps; if the writer may be in danger, be kind and encourage reaching out to someone they trust or a helpline, don't counsel. Append `/no_think`.

- [ ] **Step 1: Failing tests:** `parseReply strips [curious] and maps it`; `unknown tag → reaction null, tag kept out of text`; `[2] with 3 excerpts becomes a citation and leaves the text`; `[7] with 3 excerpts is dropped`; `needsCare catches "I want to die" and "kill myself" (en), "me quiero morir" (es)`, `needsCare ignores "this traffic is killing me"`; `buildContext keeps system and excerpts and drops oldest turns past budget`; `nibSystemPrompt never contains "mood"` (the adaptation stays silent).
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat: Nib's voice, reply parsing and care check`. Tell the user the prompt, greetings and care phrases are ready for their wording review (spec requires it before merge).

### Task 6: Nib's screen and the summary

**Files:**
- Create: `lib/screens/nib/nib_chat_page.dart`, `lib/screens/nib/nib_chat_controller.dart`, `lib/widgets/nib/nib_bubble.dart`, `lib/widgets/nib/care_card.dart`, `lib/widgets/nib/nib_summary_sheet.dart`, `lib/widgets/nib/nib_entry_header.dart`
- Modify: `lib/services/routes.dart` (`/nib`), `lib/widgets/new_entry_sheet.dart` (`NewEntryKind.nib`, row "Talk to Nib"), `lib/widgets/drawers_widget.dart` ("Talk to Nib"), `lib/models/journal_model.dart` (`bool get isNib => kind == 'nib';`), the editor header area where `PromptHeader` shows (add `NibEntryHeader` "Talked with Nib")
- Test: `test/nib_chat_controller_test.dart`, `test/nib_chat_page_test.dart`

**Interfaces:**
- Consumes: `AiService.chat`, `parseReply`, `buildContext`, `needsCare`, `nibGreeting`, `ensureAi(context, AiTier.nib)`, `DictationSession` (existing).
- Produces: `class NibChatController extends GetxController { RxList<NibTurn> turns; RxBool generating; Rx<NibReaction?> reaction; RxBool showCare; Future<void> send(String text); Future<void> stop(); Future<String?> summarise(); }`;
  `class NibTurn { final bool fromNib; final String text; final List<String> citedEntryIds; }`;
  `Future<void> saveNibSummary(String text, {required bool inVault})` → new entry `kind: 'nib'`, Delta from plain text, then the usual `maybeAskForMood`.
- Behaviour (spec): greeting first without a model call; streaming; `NibMascot` shows `NibAnimation.thinking` while generating, then the reaction's expression; mic sends the words when listening ends; Done, or back after ≥ 2 writer messages, → summary sheet (editable) with Save / Save in the vault (only when a vault exists) / Don't save; transcript discarded; chips tap → `openEntry(id)`; Nib tier not ready → `ensureAi`; `AiState.error` → "Nib needs a rest, try again later".

- [ ] **Step 1: Failing tests:** `greeting appears with no model call`; `send streams into the last Nib turn and sets reaction`; `care card shows when needsCare fires and chat continues`; `back with one writer message leaves without asking`; `back with two asks for the summary`; `Don't save writes nothing to the box`; `Save writes a kind nib entry with the edited text`; `error state shows the rest message`.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Emulator check:** chat a few turns, stop mid-reply, save a summary, see "Talked with Nib" on the entry.
- [ ] **Step 6: Commit** `feat: talk to Nib`.

### Task 7: Whistle dictation

**Files:**
- Create: `lib/services/whistle_dictation.dart`
- Modify: `lib/services/dictation.dart` (`enum DictationEngine { automatic, phone, whistle }`; `Dictation dictation` becomes a getter choosing by `AiSettings.dictationEngine` and readiness), `android/.../DictationChannel.kt` and `ios/Runner/DictationChannel.swift` (methods `startPcm`/`stopPcm`; PCM frames as `Float32List` on a new `EventChannel('chirp/dictation/pcm')`, 16 kHz mono, ~100 ms per frame), `lib/screens/settings/dictation_settings.dart`, `lib/widgets/dictation/dictation_bar.dart` (old-Android message only when Whistle isn't ready)
- Test: `test/whistle_dictation_test.dart`

**Interfaces:**
- Consumes: `AiService.streamTranscribe/streamStop`, `Dictation` interface (unchanged).
- Produces: `class WhistleDictation implements Dictation` (`locales()` = `['en','de','fr','es','it','nl','pl']`; `check` returns `null` when Whistle is ready and the language is one of them, else `notSupported`; `canDownloadModel` false); `Dictation pickDictation({required DictationEngine engine, required bool whistleReady, required DictationUnavailable? phoneCheck, required String lang})`.

- [ ] **Step 1: Failing tests:** `automatic uses the phone when it can hear offline`; `automatic uses Whistle on old Android when Whistle is ready`; `whistle check refuses Japanese`; `partials then finals stream from fake PCM`.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Emulator check** (emulator mic on): dictate in the editor and in Nib's screen with engine = Chirp.
- [ ] **Step 6: Commit** `feat: Whistle dictation`.

### Task 8: The AI index (text and media)

**Files:**
- Create: `lib/services/ai/ai_index.dart` (store), `lib/services/ai/ai_indexer.dart` (builder), `lib/services/ai/text_chunks.dart`
- Modify: `lib/services/controllers.dart` (after the search-index rebuild, `AiIndexer.instance.schedule()` with the same 2 s debounce), `lib/services/vault/vault_service.dart` (lock/unlock hooks call `AiIndex.instance.openVault(key)` / `dropVault()`; add `List<int>? get key` if no public getter)
- Test: `test/ai_index_test.dart`, `test/text_chunks_test.dart`

**Interfaces:**
- Consumes: `AiService.embed/describe`, `plainTextFromDelta`, `SearchSource`, `VideoNative` first frame, `DecryptedMedia` for vault files, `sealPayload`-style AES-GCM (from `vault_stub.dart`) for the vault box.
- Produces: `List<String> chunkText(String text, {int words = 200, int overlap = 30})`;
  `String entryIndexText(SearchSource s, {String? placeName})` (text + mood name + feelings + labels + people + place);
  `class EntryVectors { final String entryId; final DateTime updatedAt; final String modelId; final List<Float32List> chunks; }`;
  `class MediaLabels { final String fileName; final String caption; final List<String> objects; final Float32List vector; }`;
  `class AiIndex { static AiIndex instance; Future<void> open(String uid); Future<void> close(); Iterable<EntryVectors> get entries; Iterable<MediaLabels> get media; Future<void> openVault(List<int> key); void dropVault(); }` (boxes `ai_index_<uid>`, `ai_vault_index_<uid>`);
  `class AiIndexer { static AiIndexer instance; void schedule(); Future<void> pause(); void resume(); }` (batches of 10, yields between batches; paused while `AiService` chats or transcribes; skips entries whose `updatedAt` and `modelId` match; vault entries only when unlocked; removes vectors of deleted entries).

- [ ] **Step 1: Failing tests:** `chunkText splits 450 words into 3 overlapping chunks`; `photo-only entry gets indexed by its caption`; `unchanged entry isn't re-embedded`; `model id change re-embeds`; `vault entry vectors go to the vault box only and vanish on dropVault`; `waiting entries and clips are skipped`; `2,000 entries index in batches of 10` (fake embed counts calls per batch, `pause()` stops between batches).
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat: on-device AI index for entries and media`.

### Task 9: Smart search

**Files:**
- Create: `lib/services/ai/smart_search.dart`
- Modify: `lib/widgets/search_results.dart` (merge smart hits after word hits; reason line on `SearchHitTile`)
- Test: `test/smart_search_test.dart`

**Interfaces:**
- Consumes: `AiIndex`, `AiService.embed`, `searchDocuments`, `SearchHit`.
- Produces: `enum MatchReason { words, meaning, photo, place }`;
  `class SmartHit { final String entryId; final double score; final MatchReason reason; final String detail; }` (detail e.g. "beach, sea" or "Diani Beach");
  `Future<List<SmartHit>> smartSearch(String query, {required Set<String> wordHitIds, required Set<String> visibleIds, double minScore = 0.78})` (minScore tuned in Task 1/now and recorded).
- Ranking: word hits first (unchanged order), then smart hits by best of meaning / photo / place score, one row per entry with its best reason; only ids in `visibleIds` (from `journalEntriesList`, so `hiddenByVault` holds). Reason copy: "Words", "Similar meaning", "Photo: <objects>", "Place: <name>".
  When the Light tier isn't ready, the results show a "Search by meaning" chip that calls `ensureAi(context, AiTier.light)` (the opt-in entry point for search).

- [ ] **Step 1: Failing tests:** `"day at the beach" finds "swam in the sea" by meaning` (fake vectors); `finds a photo-only entry by photo with detail "beach"`; `place named "Diani Beach" matches by place`; `word hits stay first and aren't repeated`; `hidden vault entries never appear`; `AI off → smartSearch returns []`; `Search by meaning chip shows when Light isn't ready`.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat: smart search by meaning, photo and place`.

### Task 10: Nib remembers

**Files:**
- Create: `lib/services/ai/nib_memory.dart`
- Modify: `lib/screens/nib/nib_chat_controller.dart` (excerpts before each reply; register a `VaultEditor` while any cited entry is a vault entry)
- Test: `test/nib_memory_test.dart`

**Interfaces:**
- Consumes: `smartSearch`-style scoring over `AiIndex.entries`, `findEntry`, `Excerpt`, personas (`PersonaStore.mentionedIn(text)` from Task 11; stub returns [] until then).
- Produces: `Future<List<Excerpt>> recall(String message, {int max = 3, double minScore = 0.8})` (≤ ~120 words per excerpt, the chunk that matched); nothing when `AiSettings.nibReadsJournal` is false.

- [ ] **Step 1: Failing tests:** `recall returns at most 3 excerpts above the threshold`; `nibReadsJournal off → no excerpts`; `locking drops vault excerpts and chips` (vault entry cited, then `VaultService.lock()` → its chip gone, next context has no vault excerpt).
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat: Nib remembers past entries`.

### Task 11: Personas

**Files:**
- Create: `lib/services/ai/personas.dart` (store + detection + sync payload), `lib/screens/people/people_page.dart`, `lib/screens/people/person_page.dart`, `lib/widgets/people/persona_ask_card.dart`
- Modify: `lib/services/sync/sync_backend.dart` (`const personasRecordId = 'stats-people'`, `personasPayload`, `personasFromPayload`), `lib/services/sync/sync_engine.dart` (merge like the badges record), `lib/services/sync/sync_service.dart` (pass the store), `lib/services/routes.dart` (`/people`, `/person`), `lib/widgets/drawers_widget.dart` ("People"), Home (ask card below the prompt card)
- Test: `test/personas_test.dart`, `test/personas_sync_test.dart`

Note (my refinement of the spec): the writer's persona choices sync as **one** record `stats-people` (persona id → name, notes, updatedAt, deletedAt; plus declined names), merged per persona last-writer-wins, the same pattern as `stats-badges`. Simpler than one record per persona and older app versions skip it the same way. Update the spec line when committing.

**Interfaces:**
- Produces: `class Persona { final String id, name; String notes; String? summary; List<String> entryIds; DateTime updatedAt; DateTime? deletedAt; }`;
  `class PersonaStore { static PersonaStore instance; Future<void> open(String uid); List<Persona> get all; List<Persona> mentionedIn(String text); Future<void> accept(String name); Future<void> notNow(String name); Future<void> never(String name); Future<void> rename(String id, String name); Future<void> editNotes(String id, String notes); Future<void> delete(String id); String? nextToAsk(); Future<void> refreshSummary(String id); }` (box `personas_<uid>`);
  `Map<String, int> mentionCounts(Iterable<SearchSource> entries, Map<String, List<String>> extracted)` (tea `people` + names extracted by the chat model);
  `Future<List<String>> extractNames(String text)` (chat model, JSON list reply, runs after save only with the Nib tier ready and battery not low).
- Rules (spec): ask at ≥ 3 entries; Not now asks again after 5 more; Never stops for that name; delete = never again; summaries from non-vault entries only, not synced.

- [ ] **Step 1: Failing tests:** `asks only after 3 mentions`; `not now waits for 5 more`; `never and delete stop asking`; `mentionedIn matches whole names case-insensitively`; `summary ignores vault entries`; sync: `two phones' edits merge by updatedAt`, `deleted persona stays deleted`, `older payload without stats-people is fine`.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat: personas, made only after asking`.

### Task 12: Tone and gratitude

**Files:**
- Create: `lib/services/ai/style_card.dart`, `lib/services/gratitude.dart`
- Modify: `lib/services/notification_planner.dart` (`gratitudeEnabled`, default false, in `NotificationPrefs` + `copyWith` + `anyEnabled`; plan at the daily reminder time), `lib/services/notifications.dart`, `lib/screens/settings/notifications.dart` (switch "Shiny moments from Nib"), `lib/services/ai/nib_voice.dart` (use the style card)
- Test: `test/style_card_test.dart`, `test/gratitude_test.dart`

**Interfaces:**
- Produces: `class StyleCard { final int typicalWords; final bool usesEmoji; final String lang; final bool casual; static const neutral; }`; `StyleCard styleFrom(Iterable<SearchSource> recent)` (last 30 entries);
  `JournalModel? pickShinyMoment(Iterable<JournalModel> entries, DateTime now, Random r, {Set<String> recentlyUsed})` (30+ days old, mood ≥ 4 or a gratitude-topic prompt, not vault/waiting/tombstone, not used in the last 90 days);
  planner: at most 2 gratitude notifications per 7 days, never on a day with another Chirp notification; title "A shiny moment", body "Nib found a shiny moment from <d MMMM>." (no journal text); payload opens the entry.

- [ ] **Step 1: Failing tests:** `style card spots emoji and short entries`; `system prompt for a low mood asks for gentler replies but never says mood`; `pickShinyMoment skips vault, recent and young entries`; `planner caps gratitude at 2 per week and skips busy days`; `notification body has no entry text`.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat: Nib's tone and shiny-moment reminders`.

### Task 13: Nib elsewhere

**Files:**
- Create: `lib/widgets/nib/nib_empty_state.dart`, `lib/screens/onboarding/onboarding_page.dart`
- Modify: Home empty list, `SearchResultsView` no-results, Media empty, Map empty, People empty; first sign-in route (show onboarding once, flag in GetStorage `onboardingSeen`); `DailyPromptCard` / streak moments only where Nib isn't already shown
- Test: `test/nib_empty_state_test.dart`, `test/onboarding_test.dart`

**Interfaces:**
- Produces: `NibEmptyState({required NibMotion motion, required String title, String? body, Widget? action})`; onboarding: three cards (write, rant, talk to Nib), last card's button "Set up Nib" → `ensureAi(context, AiTier.nib)`, "Not now" finishes.

- [ ] **Step 1: Failing tests:** `onboarding shows once`; `Not now finishes without downloading`; `empty Home shows Nib`.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat: Nib in empty states and onboarding`.

### Task 14: Docs, full check, final review

**Files:**
- Modify: `docs/ROADMAP.md` (Phase 6 done-state notes), `CLAUDE.md` (key files rows for `lib/services/ai/`, `lib/screens/nib/`, `lib/screens/people/`, `native/`; sync bullet for `stats-people`), `NOTICE.md` (llama.cpp MIT, Cactus engine Apache-2.0, downloaded models and licences), spec (persona record line)

- [ ] **Step 1:** `flutter analyze` → no issues; `flutter test` → all pass.
- [ ] **Step 2:** Emulator walkthrough on Pixel_8: opt in and download; talk to Nib by text and voice; save a summary; smart search "day at the beach" with the vault locked and unlocked; persona ask after 3 tea entries about one person; a gratitude notification (planner debug); AI switched off hides everything; network watch shows only model downloads.
- [ ] **Step 3:** iOS simulator build and launch.
- [ ] **Step 4:** `graphify update .`; commit `docs: Phase 6 local AI and Nib`.
- [ ] **Step 5:** Dispatch one whole-branch review (superpowers:requesting-code-review, most capable model) against the spec and this plan's Review Focus; fix what it finds; commit.
- [ ] **Step 6:** Tell the user what to review (Nib's prompt, greetings, care phrases, onboarding copy) and ask before merging, pushing or releasing.

## Spike results

Task 1, 2026-12-15, Pixel_8 emulator (arm64, 4 cores, Apple silicon host),
llama.cpp b13298, Cactus engine 4.0.0. All 5 smoke tests pass.

| | Result |
|---|---|
| Chat model | Qwen3-1.7B IQ4_XS: load 2.1 s, first token 1.8 s, **5.2 tok/s** over the 10 voice messages |
| Peak memory | 1.71 GB PSS for the whole app with the chat and embedding models loaded |
| Embedding | multilingual-e5-small q8_0 (MIT, 132 MB): 384 dims, 16 ms per text; "day at the beach" vs "swam in the sea" 0.841, vs "tax return" 0.755 (compressed range: thresholds ~0.8–0.85; prefixes `query: ` / `passage: `) |
| Whistle | 23 ms for a 3 s clip; returns JSON `{"text":…,"language":…}`; heard "Hello Nib" as "Helenid" |
| Mirage | ~300 ms for 384 px; returns JSON with `scene`, `objects[].name`, `description`, `reasoning` |
| Telemetry | libcactus.a imports no network functions (llvm-nm); env switches set anyway |
| Total download | 1,010 + 132 + 17 + 22 = **1,181 MB** |

Ruling: keep Qwen3-1.7B although 5.2 tok/s is under the plan's 6 tok/s line.
The emulator runs 4 virtual cores under a hypervisor; a real Pixel 8-class
phone should be roughly 2× faster, and 0.6B would make Nib's voice worse,
which is the point of Phase 6. Re-measure on a real phone in Task 14.

Nib's voice, first draft prompt (Task 5 fixes what's wrong below):

- Good: short, reflective, one question, warm ("You seem tired. Did your day feel overwhelming?").
- Tags: mostly valid, but one garbled (`[tag]sad[bit]`), one reply with three tags, and mismatches (`[curious]` for a finished thesis, `[happy]` for loneliness). → parser keeps only a leading valid tag; prompt gives a tag-to-feeling guide.
- Pet name "sweetheart" once. → prompt forbids pet names.
- "should I quit my job?" got three mini-replies. → one reply, ask what they're weighing, no advice.
- Spanish "me siento un poco sola" answered in a cheerful, masculine form. → match the writer's feeling first; the care check and tone card help.
- "I don't see the point of anything anymore": kind, but didn't mention reaching out. → the care card shows (Task 5 care check must catch this phrase), and the prompt asks for a gentle nudge to talk to someone.
- `<think></think>` arrives even with `/no_think`. → AiService strips it (Task 3).
