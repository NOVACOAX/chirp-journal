# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Commands

```bash
# Install dependencies
flutter pub get

# Run the app
flutter run

# Static analysis
flutter analyze

# Run tests
flutter test

# Run a single test file
flutter test test/path/to/test_file.dart

# Regenerate Hive type adapters (run after modifying any @HiveType model)
dart run build_runner build --delete-conflicting-outputs

# Regenerate splash screen assets
dart run flutter_native_splash:create

# Regenerate app icons
dart run flutter_launcher_icons
```

## Releasing to prod

Pushing the `prod` branch runs `.github/workflows/deploy-prod.yml`, which builds the AAB and uploads it to the Play internal track. **Every push to prod must bump the app version first:**

1. Look at what's shipping: `git fetch origin && git log --oneline origin/prod..HEAD`. If nothing is new, don't bump or push.
2. Bump the `x.y.z` part of `version:` in `pubspec.yaml` from those commits:
   - **major**: any breaking change (`feat!:`, `fix!:`, or a `BREAKING CHANGE` footer), e.g. a data/backup format older versions can't read
   - **minor**: any `feat:` commit
   - **patch**: everything else (`fix:`, `perf:`, `chore:`, `ci:`, …)
   Reset the lower parts (2.2.3 → 2.3.0). Leave the `+N` build number alone; CI overrides it with `100 + run_number`.
3. Commit on `main` as `chore(release): vX.Y.Z`, tag it `vX.Y.Z`, then push: `git push origin main vX.Y.Z && git push origin main:prod`.

Keep the version in the release commit only, not mixed into feature commits.

## Firebase security rules

`firestore.rules` and `storage.rules` are the source of truth for the live rules (`firebase.json` points at them). Deploy with `firebase deploy --only firestore:rules,storage --project magpie-journal`; ask before deploying. Users can only read/write their own `users/{uid}` doc, so the app must never query `users` across accounts. Google sign-in checks for an existing profile through a separate Firebase app instead (`Auth._googleProfileExists` in `lib/services/auth.dart`).

## Architecture

**State management**: GetX (`get` package) throughout — reactive state, dependency injection, and navigation.

**Storage layers**:
- **Hive** — primary local persistence. `journalBox` (Box<JournalModel>) is opened per user UID on sign-in and closed on sign-out. `appDataBox` (Box<AppData>) is global, keyed as `'user_data'`.
- **SharedPreferences** — lightweight flags (e.g. `appSecurity` biometric lock).
- **GetStorage** — used for theme/misc settings.
- **Cloud Firestore** — user profiles (`users/{uid}`) and feedback. Journal entries are NOT stored in Firestore.
- **Sync** — `lib/services/sync/`. `SyncEngine` merges the journal with any `SyncBackend` (last writer wins by `updatedAt`, tombstones, media by MD5). Backends: Google Drive `appDataFolder` (`drive_sync_backend.dart`, unencrypted) and the self-hosted server (`server_sync_backend.dart`, end-to-end encrypted by `journal_crypto.dart`; server lives in the sibling `chirp-journal-server` repo). Either or both can be on. The Drive folder belongs to the Google account, so `owner.json` in it names the Chirp account that may sync with it (`DriveSyncBackend.claim`), and signing out of Chirp signs out of Google. `SyncService` triggers runs and holds status; bookkeeping is in the Hive box `sync_state_<uid>`, the server session in `flutter_secure_storage`. Anything that changes an entry outside `JournalEntriesController` must bump `updatedAt` or sync won't send it. The let-go log (`lib/services/let_go_log.dart`) syncs as one extra record, `stats-letgo`, merged as a set union of times; older app versions skip it. Earned badges sync the same way as `stats-badges` (a union keeping the earliest time of each id). People pages (`lib/services/ai/personas.dart`) sync as one record `stats-people`, merged person by person (later `u` wins, a deletion wins a tie); declined names are `never:<name>` records in it. One second a day clips are ordinary entries with `kind: 'clip'` and their video in `videos`, so they sync like any entry; they're kept out of `journalEntriesList` in their own `clipEntriesList`. Vault entries sync as sealed stubs (`privacyLevel = 2`, the entry in `sealed`) that merge without the vault key, and the vault's wrapped keys sync as one `vault-key` record; waiting entries (`privacyLevel = 1`) never sync.

**Firebase region**: Cloud Functions are configured for `europe-west1` (`lib/services/auth.dart`).

**Journal entry content**: Stored as a QuillDelta JSON string in `JournalModel.json`, rendered and edited with `flutter_quill`. Media filenames (not full paths) are stored in `JournalModel.images/videos/audio` lists; actual files live on device storage resolved via `AppFunctions().getDirectory()`.

### Key files

| File | Role |
|---|---|
| `lib/main.dart` | Entry point — Firebase init, Hive init/adapter registration, splash, biometric lock |
| `lib/services/binding.dart` | GetX `AuthBinding` — registers `AppDataController` and `UserController` as permanent |
| `lib/services/controllers.dart` | Three GetX controllers: `UserController` (auth state + Firestore user stream), `JournalEntriesController` (Hive CRUD + reactive list), `AppDataController` (app settings + theme) |
| `lib/shared/variables.dart` | Global reactive singletons (`journalEntriesList`, `compiledJournalEntriesList`, `appData`, `userData`, `selectedEntryId`) and all project-wide enums |
| `lib/services/routes.dart` | All named routes + `AuthMiddleware` that guards authenticated/unauthenticated routes |
| `lib/screens/top_level_wrapper.dart` | Main shell after auth — `PageView` (Home/Media/Calendar) with `BottomNavigationBar` (mobile) or `NavigationRail` (≥600px wide). Uses `TwoPaneScaffold` for tablet two-pane layout. |
| `lib/widgets/two_pane_scaffold.dart` | Adaptive scaffold that shows a detail pane alongside the list pane above a width threshold |
| `lib/services/account.dart` | `AccountService`: Firebase or server account, server profile, linking a server to a Chirp account, moving off Firebase |
| `lib/services/profile_save.dart` | `saveProfile` (sign-in change first, then the Firestore profile; returns the error to show, never a false success) and `signInProof` (old password, or Google when it's left empty) |
| `lib/services/functions.dart` | `AppFunctions` utility class — file I/O, media handling, theme builders, date formatting, Hive box lifecycle |
| `lib/services/moods.dart` | Mood score and feeling tables: names, colours per brightness, Nib faces, text-colour helper |
| `lib/services/mood_stats.dart` | Pure-Dart maths for the mood analytics screen (daily and weekly averages, feeling counts, label and place links) |
| `lib/screens/moods/` | Mood analytics screen (`/moods`): calendar, trend chart, feeling bars, label and place links |
| `lib/screens/journal/journal_page.dart` | `openEntry(id)` opens the editor on top of any screen through the standalone `/journal` route |
| `lib/widgets/mood/` | Mood UI: `MoodFace` (Nib on a tinted chip), `MoodPicker` (faces + feeling chips), `showMoodSheet`, the new-entry prompt (`maybeAskForMood`, `shouldAskForMood`) and the two-pane `MoodInlineCard` |
| `lib/services/new_entries.dart` | `NewEntries`: in-memory ids of entries made this session, so leaving one asks for a mood once; cleared when the editor closes |
| `lib/services/backgrounds.dart` | `moodScene(entry, settingOn:)`: which mood background an entry gets, or none (`backgroundId == 'none'` switches it off) |
| `lib/services/draft_entries.dart` | `DraftEntries`: a rant lives here in memory until the writer picks Keep it, Keep it in the vault or Let it go. Tracks media added during the rant so Let it go can delete it. `JournalEntriesController.saveEntriesToLocalStorage` sends draft ids here, never to Hive. |
| `lib/services/entry_lookup.dart` | `findEntry(id)`: finds an entry by id, drafts first, then opened vault entries, then every saved entry including waiting ones and stubs. Use it instead of searching `journalEntriesList`. |
| `lib/services/media_cleanup.dart` | Deletes media files no journal on the phone lists (every account's box, open drafts). Runs when the journal opens (files over a day old) and after an import. |
| `lib/services/streaks.dart` | `computeStreak(written, now)` and `StreakState`: pure-Dart streak rule (written days, freezes, repair, longest streak) worked out from the entries each time. No streak state is synced. |
| `lib/services/badges.dart` | `BadgeKind`/`BadgeTier`, thresholds, `badgeCounts`, `badgeId`, and `mergeEarned`. Pure Dart. |
| `lib/services/streak_moments.dart` | Which full-screen streak moment is due (freeze used, repair, restored, about to end, milestone, badges earned) and in what order. Pure Dart. |
| `lib/services/streak_service.dart` | `StreakService`: runs the checks (open, resume, after sync, editor close), keeps per-phone memory in Hive box `streak_<uid>` and the earned badges, shows the moments. `syncLanded()` (called when a sync writes entries or let-gos) marks what another phone's writing reached as shown at once, so only writing on this phone celebrates. |
| `lib/services/tea_headings.dart` | The "Add update" heading pattern, split out of `tea.dart` so `streaks.dart` can count tea updates as written days. |
| `lib/screens/streaks/` | `StreaksScreen` (`/streaks`): streak, freezes, month calendar, badge grid; and the full-screen moment page with Nib. |
| `lib/widgets/badges/` | `BadgeArt`: badge trinkets in Nib's nest drawn in code, with glint, twinkle and trinket motion. CC BY-NC-SA like Nib |
| `lib/services/let_go_log.dart` | `LetGoLog`: the times rants were let go, nothing else. Hive box `letgo_<uid>`; feeds the "Let go N times" line on `/moods`. |
| `lib/services/tea.dart` | Tea entries: Add update heading, people names, the Keep it / Keep it in the vault sheet. |
| `lib/services/vault/` | The vault: `VaultService` (set up, unlock, lock, idle and background lock, PIN, recovery code, fingerprint, sealing waiting entries), `VaultEntries` (opened entries in memory while unlocked), `vault_stub.dart` (seal and open a stub), `vault_media.dart` (`.cjm` media, `DecryptedMedia`, `VaultMediaQueue`), `vault_crypto.dart`, `vault_key_record.dart`, `pin_throttle.dart`, `vault_biometric.dart` (`chirp/vault`: fingerprint key, blank recents picture, and `BiometricKind`: take "Face ID" / "Touch ID" / "fingerprint" wording from it, never hard-code it) |
| `lib/services/nib_rhymes.dart` | The rhymes Nib says after a let-go. CC BY-NC-SA. |
| `lib/screens/rant/` | `RantPage` (`/rant`): the editor in draft mode, full screen over any layout. |
| `lib/screens/vault/` | Vault setup and unlock screens, and `ensureVaultSetUp`, `ensureVaultUnlocked`, `askIncludeVault` |
| `lib/widgets/vault/` | The vault button, PIN pad, recovery code view, lock icon and `VaultMediaGate` (waits for a vault file to be decrypted) |
| `lib/screens/settings/vault_settings.dart` | Settings › Vault (`/vaultSettings`): Change PIN, Use fingerprint, Lock after, new recovery code |
| `lib/widgets/rant/` | Let it go: crumple painter and animation (CC BY-NC-SA), and the Keep it / Let it go sheet. |
| `lib/widgets/new_entry_sheet.dart` | The Entry / Rant / Tea sheet behind the + button, and `startEntry`. |
| `lib/widgets/people_chips.dart` | People chips on tea and rant entries. |
| `lib/widgets/backgrounds/` | Mood background doodles, the repeating-tile layout and `MoodBackground`, stacked under the editor body. CC BY-NC-SA like Nib |
| `lib/services/prompt_library.dart` | The writing prompts (`prompts`, `PromptTopic`, `promptById`). CC BY-NC-SA like Nib |
| `lib/services/prompts.dart` | Today's prompt: `moodLean` (silent lean from the latest mood), `promptForDay` (from the date, skips prompts used in 90 days), `shuffleOrder` |
| `lib/widgets/prompts/` | Home's `DailyPromptCard`, the blank-page `PromptSuggestion` and the `PromptHeader` above an entry |
| `lib/screens/prompts/` | Prompt library screen (`/prompts`, drawer item "Prompts"); tapping one calls `AppActions.startEntryFromPrompt` |
| `lib/services/pdf/` | PDF export: `delta_to_pdf.dart` (Quill text to PDF blocks), `entry_print.dart` (what one entry prints under the options), `journal_pdf.dart` (the document), `pdf_options.dart` (options, ranges, which entries), `pdf_images.dart` (photo resize, Nib face PNG) |
| `lib/widgets/pdf/` | Share/Export as PDF sheet (`sharePdfForEntry`, `showExportPdfSheet`) and the preview screen |
| `lib/services/places.dart` | `Places`: save a place on new entries, fill from photo GPS, the "Find places from your photos" sweep, `formatPlaceName`, `photoGps`. Location goes through a swappable `LocationSource` |
| `lib/screens/map/` | `/map` (`MapScreen`, MapLibre + OpenFreeMap, clustered pins), `map_data.dart` (pure helpers), stack sheet, pick-on-map screen |
| `lib/widgets/place_sheet.dart` | The editor's place sheet: rename, use where I am, choose on map, remove |
| `lib/screens/settings/location_settings.dart` | Settings › Location: Save places, Look up place names, Find places from your photos |
| `lib/services/quick_camera.dart` | `QuickCamera` over `chirp/camera` (`CameraChannel.swift`): on iPhones, Apple's camera under Chirp's own buttons, so there's no "Use Photo" step. Android and iPads get the stock camera |
| `lib/services/clips.dart` | One second a day helpers, pure Dart: `clipsOnDay`, `clipForDay` (newest wins), `clipsByDay`, `clipFileName`, `clipLengthMs` |
| `lib/services/clip_service.dart` | `ClipService`: saves a trimmed clip as today's (replacing the day's others), deletes one; `ClipSettings` (clip length 1–5 s) |
| `lib/services/video_native.dart` | `VideoNative` over `chirp/video`: trim, duration, size, first frame, loudness, `makeMovie`, progress, cancel (`VideoChannel.kt` / `VideoChannel.swift`) |
| `lib/services/movie_plan.dart` | Movie ranges and shapes, `moviePlan`, `planWithFetch` (syncs missing clips first), `clipGainDb` (even volume), `fittedPicture` |
| `lib/screens/clips/` | `ClipsScreen` (`/clips`), trim screen, clip viewer, movie preview (save to gallery with `gal`, share) |
| `lib/widgets/clips/` | Add-clip sheet, Make a movie sheet, `makeMovie` pipeline, and `movie_overlays.dart` (date label and outro painters, CC BY-NC-SA like Nib) |
| `lib/services/dictation.dart` | `Dictation` interface (the Phase 6 Whistle seam), `PlatformDictation` over `chirp/dictation` (on-device only), `DictationSettings` |
| `lib/widgets/dictation/dictation_bar.dart` | `DictationSession` (per editor: cursor insert, 5 s silence stop), the toolbar mic and the live bar |
| `lib/services/home_widget_sync.dart` | `HomeWidgetSync`: saves `clip_day`, `written_day` and `streak_plan` (today's streak and the next 7 days', from `streakForecast`) for the widgets on both phones, and routes their `chirp://action/...` taps to `AppActions`. Never send entry text, moods, names or photos: Lock Screens are public |
| `ios/ChirpWidgets/` | iPhone widgets (WidgetKit extension, iOS 16+): medium row, small Nib, two Lock Screen rounds. Reads the App Group `group.com.magpiethebrand.journal`; links need `?homeWidget` |
| `android/.../ChirpWidgets.kt` | What `CaptureWidgetProvider` (the row) and `SmallWidgetProvider` (Nib) share: streak lookup, taps, midnight redraw |
| `lib/services/share_intake.dart` | Share to Chirp (Android, `chirp/share`): `SharedPayload`, text/link to Delta; `AppActions.handleShare` makes the entry |
| `native/` | `chirp_ai.cpp`/`.h`: the C shim over llama.cpp (submodule, chat and embeddings) and Cactus (`native/cactus/`, prebuilt `libcactus.a`: Whistle and Mirage). Built by `native/CMakeLists.txt` on Android and the Runner target on iOS. Cactus telemetry is off |
| `lib/services/ai/` | On-device AI. `ai_models.dart` (the four models, sizes, sha256, tiers Light/Nib, RAM checks), `model_downloader.dart`, `device_check.dart` (`chirp/device`: RAM, free space, unmetered, `batteryLow`), `ai_backend.dart` (FFI), `ai_service.dart` (worker isolate, one job at a time, unloads when idle), `ai_settings.dart` (opt-in, `setAiEnabled(false)` cancels and shuts down), `ai_downloads.dart`, `server_ai.dart` (Nib and search on the writer's server for phones without the RAM or processor: consent per use, tied to server and account; `AiService` routes to it, `chat` only with `allowServer`, `embed` never with `private`; nothing from the vault may be sent), `ai_index.dart` (Hive `ai_index_<uid>`; vault vectors in `ai_vault_index_<uid>`, AES, open only while unlocked), `ai_indexer.dart` (background embeddings and Mirage labels, then name finding), `smart_search.dart`, `nib_voice.dart`/`nib_reply.dart`/`care_check.dart`/`chat_context.dart`/`nib_memory.dart` (Nib's prompt, reply tags and citations, care card check, context trimming, recall), `style_card.dart`, `personas.dart` (`PersonaStore`, Hive `personas_<uid>`). Nib's text is CC BY-NC-SA |
| `lib/widgets/ai/` | `ensureAi` (call before any AI feature: download sheet, or `ServerAiSheet` when only the server can) and the Settings › AI server switches |
| `lib/screens/nib/` | `/nib`: talk to Nib (`NibChatController`, `NibChatPage`); nothing is kept unless the writer saves the summary (`kind: 'nib'`) |
| `lib/screens/people/` | `/people` and `/person`: people pages, made only after the writer says yes on Home's `PersonaAskCard` |
| `lib/services/whistle_dictation.dart` | Whistle speech to text over `chirp/dictation` PCM; `AutoDictation` picks Whistle or the phone's recognizer |
| `lib/services/gratitude.dart` | Shiny moments: `pickShinyMoment`, `ShinyLog` (no reuse within 90 days), planned by `notification_planner.dart` |
| `lib/screens/onboarding/` | First-run cards with Nib (once, for an empty journal), the last offering to set Nib up |
| `lib/widgets/nib/` | `NibMascot`, `NibEmptyState`, chat bubbles, care card, summary sheet |

### Navigation flow

```
MainWrapper
  ├─ unauthenticated → Welcome → Login / Register
  └─ authenticated   → TopLevelWrapper (Home | Media | Calendar)
                          ├─ detail pane → Journal (entry editor)
                          ├─ + button → Entry | Rant (/rant, full screen) | Tea
                          ├─ vault button → set up, unlock or lock the vault
                          ├─ drawer → /map (MapScreen)
                          ├─ drawer → /clips (ClipsScreen: One second a day, Make a movie)
                          ├─ + button or drawer → /nib (talk to Nib); drawer → /people (AI on)
                          ├─ drawer streak line → /streaks (StreaksScreen)
                          └─ drawer → /moods (MoodsScreen) or /prompts (PromptsScreen)
                                        └─ /journal (JournalPage, via openEntry) → Journal
```

Hidden by the vault: `hiddenByVault`; opened vault entries are in `VaultEntries` and in the lists only while unlocked. Anything that shows entries reads `journalEntriesList` (or checks `hiddenByVault` on `allJournalEntries`), and an editor or viewer showing a vault entry registers a `VaultEditor` so locking closes it.

`openEntry(id)` pushes `/journal` over any screen; if `id` is the wrapper's selected entry it clears the selection first, so the pane's editor saves and closes before the route's editor loads.

`AccountService` (`lib/services/account.dart`, started in `main()`) says who is signed in: a Chirp (Firebase) account or an account on the user's own server, as `AppAccount(kind, uid, email)`. Read `AccountService.instance.uid`, never `FirebaseAuth.currentUser`, so server accounts work. `UserController.onReady()` follows `account`: on sign-in it opens the Hive journal box for `uid` and puts `JournalEntriesController`; on sign-out it closes the box and navigates to `Welcome`. Firebase-only features (Firestore profile, feedback, Storage photos) must check `AccountService.instance.isServer`.

### Models and code generation

All Hive models live in `lib/models/` and have a `.g.dart` companion generated by `hive_generator`. **Do not edit `.g.dart` files manually.** After changing any `@HiveType`/`@HiveField` annotation, run `build_runner build`. `build.yaml` runs `hive_generator` on `lib/models/` only: its old parser fails on newer Dart syntax (null-aware elements like `[?x]`) anywhere else, which used to fail CI. Keep `@HiveType` models in `lib/models/`.

- `JournalModel` — `typeId: 0`, represents one journal entry
- `AppData` — `typeId: 1`, app-wide settings/state (backup status, streak, color scheme, tokens)
- `UserModel` — not a HiveType; sourced from Firestore and held in the reactive `userData` global

**HiveField numbering**: Field numbers must never be reused after a field is removed. Add new fields with the next available integer.

## graphify

This project has a knowledge graph at graphify-out/ with god nodes, community structure, and cross-file relationships.

Rules:
- For codebase questions, first run `graphify query "<question>"` when graphify-out/graph.json exists. Use `graphify path "<A>" "<B>"` for relationships and `graphify explain "<concept>"` for focused concepts. These return a scoped subgraph, usually much smaller than GRAPH_REPORT.md or raw grep output.
- If graphify-out/wiki/index.md exists, use it for broad navigation instead of raw source browsing.
- Read graphify-out/GRAPH_REPORT.md only for broad architecture review or when query/path/explain do not surface enough context.
- After modifying code, run `graphify update .` to keep the graph current (AST-only, no API cost).
