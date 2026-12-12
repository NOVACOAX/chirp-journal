# Capture anywhere (Phase 4) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One second a day (clips, movie, daily reminder, streak credit), an Android home-screen widget plus a "Today's second" shortcut, on-device dictation in the editor, and Share to Chirp on Android (text or media shared from another app becomes a new entry that opens).

**Architecture:** A clip is a journal entry with `kind: 'clip'`, so sync, backup and cleanup need no change. Clips stay in `allJournalEntries` (streaks, export, `findEntry`) but are kept out of `journalEntriesList` and `privateEntriesList` and get their own `clipEntriesList`. Video trimming, the movie and speech run natively behind two method channels: `chirp/video` (Media3 Transformer / AVFoundation) and `chirp/dictation` (Android on-device `SpeechRecognizer` / iOS `SFSpeechRecognizer` with on-device recognition required).

**Tech Stack:** Flutter, GetX, Hive, Kotlin (Media3 Transformer 1.5.x), Swift (AVFoundation, Speech), `home_widget`, `gal`, `flutter_local_notifications`, `share_plus`.

**Spec:** `docs/superpowers/specs/2026-12-12-capture-anywhere-design.md`

**Execution (user's choice to save tokens):** one branch `feat/capture-anywhere`, no per-task reviews, one final review at the end.

## Global Constraints

- No new HiveField. Clip = `kind == 'clip'`, `date` = the day, `videos` = exactly one name `clip_<yyyy-mm-dd>_<random>.mp4`, no text/mood/prompt.
- Clip length comes from the setting `clipSeconds` (1–5 whole seconds, default 1, per phone in GetStorage). A source shorter than that but ≥ 1 s is used whole, cut to whole seconds. Sources under 1 s are refused. H.264/AAC MP4, source resolution capped at 1080p. Saved clips keep their length; movies can mix lengths.
- Movie: hard cuts, no transitions, no music, the clips' own sound. Portrait 1080×1920 (default) or Landscape 1920×1080, fit with black bars. Keep sound (default on). Dates always shown (no switch). Clips with no audio track must not break the join.
- Even volume: target −20 dBFS RMS, gain clamped to [−20 dB, +12 dB], peak after gain ≤ −1 dBFS, no boost when RMS < −50 dBFS.
- Each clip shows a small date ("12 Dec 2026") at the bottom inside the clip's picture, not on the black bars. The movie ends with a ~2.5 s silent Chirp Journal outro. Both look exactly as approved in Task 0.
- Missing clip files: sync first (when sync is on, up to 60 s), then skip only what's still missing.
- Dictation is on-device only: no network recognizer, no fallback. Android needs API 31+. iOS needs `supportsOnDeviceRecognition`.
- iOS gets no home-screen widget and no share extension (both need App Groups; no Apple developer account). iOS keeps the shortcut.
- Share to Chirp: everything shared at once makes one new normal entry, opened with `openEntry`; a share is handled exactly once (no second entry after rotation or reopening from Recents).
- Daily clip reminder: off by default, 20:00 by default, skipped on days that already have a clip, payload `reminder_clip`.
- Clips count as written days for streaks (same on-time rule). Clips don't count for entry, photo, prompt or mood badges.
- Every change to an entry bumps `updatedAt` (sync rule in CLAUDE.md).
- Run `dart format` only on files you edit (repo isn't fully formatted).
- Never pass `--uninstall` and never run `flutter test` on a phone: it wipes app data. Emulator: Pixel_8.

## Review Focus

1. Two phones each save a clip for the same day, then sync. Expected: the screen, movie and widget tick use the newest one; replacing or deleting the day removes both. (Task 1 test `clipForDay picks newest`, Task 3 test `saveClip tombstones every clip of that day`.)
2. A clip added for yesterday, 2 days late. Expected: it repairs the streak like an entry; one added 4 days late doesn't. (Task 1 tests.)
3. The movie range contains a clip whose video file is missing (sync hasn't fetched it yet). Expected: a sync runs first; if the file arrives it's used; if not, that day is skipped and the sheet says how many, rather than the export failing. (Task 5 tests `fetches missing clips before skipping`, `moviePlan skips clips without a file`.)
4. Dictation tapped on a phone below Android 12 or with no offline model. Expected: an explanation, nothing recorded, no network. (Task 8 test `mic explains when unavailable`.)
5. The clip reminder is planned for today, then a clip is saved for today. Expected: today's reminder is removed on replanning. (Task 6 test `no clip reminder today once today has a clip`.)
6. A photo is shared to Chirp while it's closed and signed in, then the phone is rotated and Chirp reopened from Recents. Expected: one entry with the photo, opened once. (Task 7b tests `share is handled once`, `cold start share waits for journal`.)

---

### Task 0: Design the movie date label and outro (first step, needs the user's approval)

**Files:**
- Create: `lib/widgets/clips/movie_overlays.dart`, `test/movie_overlays_test.dart`, `tool/render_movie_overlays.dart` (or a test that writes PNGs)

**Interfaces:**
- Produces:
  - `MovieDateLabel({required DateTime day, required Size frame})`: a small date ("12 Dec 2026"), white with a soft shadow, height about 3% of the frame's short side, centred at the bottom with an inset of 4% of the frame height.
  - `MovieOutro({required String rangeText, required int seconds, required Brightness brightness, required double t})`: `t` runs 0→1 over the outro's 2.5 s. The background is #fdfcfb (light) or #252813 (dark). Nib, "Chirp Journal", and a line like "December 2026 · 31 seconds" fade in. Nib uses `lib/widgets/nib/`.
  - `Future<Uint8List> renderToPng(Widget w, Size size)`: offscreen render via `RenderRepaintBoundary` / `toImage`. Later tasks use it for labels and outro frames.
  - `const Duration outroLength = Duration(milliseconds: 2500)`, `const int outroFps = 30`.

- [ ] **Step 1:** Write the widgets and `renderToPng`. Test `renders date label and outro at portrait and landscape sizes` (non-empty PNGs of the right size).
- [ ] **Step 2:** Render mockups to the scratchpad: a portrait and a landscape frame with a sample clip picture plus the date (including one letterboxed clip, to show the date sits inside the picture), and outro frames at t = 0, 0.5 and 1 in light and dark.
- [ ] **Step 3:** Show the mockups to the user and adjust until they approve. **Don't start Task 5 Step 3 before this approval.**
- [ ] **Step 4: Commit** `feat: movie date label and outro design`.

### Task 1: Clip entries, lists, streaks, badges

**Files:**
- Modify: `lib/models/journal_model.dart` (getter only, near `isTea` at line 95)
- Create: `lib/services/clips.dart`
- Modify: `lib/shared/variables.dart` (after `privateEntriesList`), `lib/services/controllers.dart:212-228`, `lib/services/badges.dart:43-58`, `lib/services/places.dart:180` (skip clips)
- Test: `test/clips_test.dart`, add cases to `test/streaks_test.dart` and `test/badges_test.dart`

**Interfaces:**
- Produces: `bool get JournalModel.isClip` (`kind == 'clip'`); `const String clipKind = 'clip'`; `RxList<JournalModel> clipEntriesList` (live clips, newest first); in `clips.dart`:
  - `JournalModel? clipForDay(Iterable<JournalModel> clips, DateTime day)`: the live clip for that local day with the newest `updatedAt`.
  - `List<JournalModel> clipsOnDay(Iterable<JournalModel> clips, DateTime day)`: every live clip for that day.
  - `Map<DateTime, JournalModel> clipsByDay(Iterable<JournalModel> clips, DateTime from, DateTime to)`: inclusive local days, one per day (newest).
  - `String clipFileName(DateTime day, Random rng)` returns `clip_2026-12-12_<8 hex>.mp4`.

- [ ] **Step 1: Write failing tests** in `test/clips_test.dart`: `clipForDay picks newest` (two clips on the same day with different `updatedAt` → the newer one); `clipForDay ignores tombstones`; `clipsByDay is inclusive and one per day`; `clipFileName format` (matches `^clip_2026-12-12_[0-9a-f]{8}\.mp4$`). In `streaks_test.dart`: `clip counts as written day` (a clip entry dated yesterday and made yesterday → that day is in `writtenDays`); `late clip within 2 days repairs`; `clip made 4 days late does not count`. In `badges_test.dart`: `clips do not count as entries or photos` (`badgeCounts` with one entry plus one clip → the entry count is 1).
- [ ] **Step 2: Run** `flutter test test/clips_test.dart test/streaks_test.dart test/badges_test.dart`. Expected: FAIL (undefined `isClip`, `clipForDay`, …).
- [ ] **Step 3: Implement.** `writtenDays` already counts every live entry, so a clip needs nothing there; only check the tests pass. In `badgeCounts` skip `entry.isClip` before `live++`. In `updateJournalEntriesList` build `journalEntriesList` from `!isPrivate && !isClip`, `privateEntriesList` from `isPrivate && !isClip`, and `clipEntriesList` from `isClip`. Leave `allJournalEntries` with every live entry. In `Places` backfill and `mappableEntries`, skip clips. `canPinAnother` already reads `allJournalEntries`; clips are never pinned, so there is no change.
- [ ] **Step 4: Run** the same tests plus `flutter test test/home_rows_test.dart test/search_index_test.dart test/streak_service_test.dart`. Expected: PASS.
- [ ] **Step 5: Commit** `feat: clip entries kept out of journal views, counted for streaks`.

### Task 2: Native video channel: trim and first frame

**Files:**
- Create: `lib/services/video_native.dart`, `android/app/src/main/kotlin/<pkg>/VideoChannel.kt`, `ios/Runner/VideoChannel.swift`
- Modify: `MainActivity.kt` (register channel), `ios/Runner/AppDelegate.swift`, `android/app/build.gradle` (add `androidx.media3:media3-transformer`, `media3-effect`, `media3-common` 1.5.1, or the newest that builds with AGP 8.9.1)
- Test: `test/video_native_test.dart`

**Interfaces:**
- Produces (class `VideoNative`, static, channel `chirp/video`, progress on the EventChannel `chirp/video/progress`):
  - `Future<int> durationMs(String path)`
  - `Future<void> trim({required String src, required int startMs, required int lengthMs, required String dst})`: exactly `lengthMs`, H.264/AAC, longest side ≤ 1920 (1080p).
  - `Future<String> firstFrame(String path, String dstJpg)`
  - `Future<({double rmsDb, double peakDb})?> audioLevel(String path)`: null when there's no audio track. Task 5 adds the native body.
  - `Future<void> makeMovie({required List<({String path, String labelPng, double gainDb})> clips, required String outroFramesDir, required int width, required int height, required bool keepSound, required String dst})`. Task 5 adds the native body; the Dart signature is added now.
  - `Stream<double> progress`, `Future<void> cancel()`
  - Errors come back as `PlatformException` codes `too_short`, `failed`, `cancelled`.

- [ ] **Step 1: Write failing test** `video_native_test.dart` using `TestDefaultBinaryMessengerBinding` mock handlers: `trim sends src startMs dst`; `too_short surfaces as PlatformException code too_short`.
- [ ] **Step 2: Run** `flutter test test/video_native_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement Dart wrapper and native.** Android `trim`: `MediaItem.ClippingConfiguration(startMs, startMs+lengthMs)`, `Presentation.createForHeight(min(h,1080))` only when the source is bigger, `Transformer` with `setVideoMimeType(H264)` and `setAudioMimeType(AAC)`, completed via `Transformer.Listener`. Refuse with `too_short` when the duration is under 1000 ms. `firstFrame`: `MediaMetadataRetriever.getFrameAtTime(0)`. iOS: `AVAssetExportSession` with `timeRange`, preset `AVAssetExportPreset1920x1080`; first frame with `AVAssetImageGenerator`.
- [ ] **Step 4: Run** the test (PASS) and `flutter build apk --debug` (builds).
- [ ] **Step 5: Commit** `feat: native trim and first-frame channel`.

### Task 3: Saving clips, add sheet, trim screen

**Files:**
- Create: `lib/services/clip_service.dart`, `lib/widgets/clips/add_clip_sheet.dart`, `lib/screens/clips/trim_screen.dart`, `lib/screens/settings/clip_settings.dart` (Settings › One second a day: the clip length slider)
- Modify: `lib/screens/settings/settings.dart` (a "One second a day" row)
- Test: `test/clip_service_test.dart`, `test/trim_screen_test.dart`

**Interfaces:**
- Consumes: Task 1 helpers, `VideoNative.trim/firstFrame/durationMs`, the existing `JournalEntriesController` save path, `AppFunctions().getDirectory()`.
- Produces:
  - `class ClipService` (singleton `ClipService.instance`): `Future<JournalModel> saveClip(DateTime day, String trimmedPath)` moves the file into the media folder, creates a clip entry, and tombstones every other clip of that day (`clipsOnDay`, bumping `updatedAt`). `Future<void> deleteClip(DateTime day)` tombstones every clip of that day. After either call it calls `StreakService` (the same hook entry saves use), the widget refresh (Task 7, a no-op until then) and notification replanning.
  - `Future<void> showAddClipSheet(DateTime day)`: options **Record** (`image_picker` camera video, `maxDuration: 10 s`), **Choose from gallery**, **From this day's entries** (only when entries dated that day list videos). The chosen source opens `TrimScreen`.
  - `int clipLengthMs(int sourceMs, int clipSeconds)` in `clips.dart`: `min(clipSeconds, sourceMs ~/ 1000) * 1000`, or 0 when the source is under 1 s (refused).
  - `ClipSettings.clipSeconds` (get/set, GetStorage key `clipSeconds`, clamped 1–5, default 1) in `lib/services/clip_service.dart`.
  - `TrimScreen({required String source, required DateTime day})`: a looping `VideoPlayer` restricted to `[startMs, startMs+lengthMs]` with `lengthMs = clipLengthMs(...)`, a strip of 8 thumbnails (`get_thumbnail_video`), a draggable 1-second window, a preview mute toggle, and Save / Cancel. Save calls `VideoNative.trim` to a temp file, then `ClipService.saveClip`. On `too_short` it shows the snackbar "That video is shorter than a second."

- [ ] **Step 1: Write failing tests:** `saveClip creates a clip entry with one video`; `saveClip tombstones every clip of that day` (two existing clips on the day → both deleted, `updatedAt` bumped); `deleteClip tombstones all of that day`; widget test `trim window clamps to video end` (clipSeconds 1, a 3000 ms source dragged past the end → `startMs == 2000`); `clipLengthMs` cases `(3000,1)→1000`, `(3000,5)→3000`, `(7400,5)→5000`, `(2500,3)→2000`, `(800,1)→0`; `clipSeconds defaults to 1 and clamps to 1..5`; widget `clip length slider` in Settings › One second a day (5 divisions, label "3 seconds", saves the value).
- [ ] **Step 2: Run** `flutter test test/clip_service_test.dart test/trim_screen_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the files above. For the Hive setup in tests, follow `test/support/`.
- [ ] **Step 4: Run** the tests. Expected: PASS.
- [ ] **Step 5: Commit** `feat: add and trim a day's clip`.

### Task 4: One second a day screen

**Files:**
- Create: `lib/screens/clips/clips_screen.dart`, `lib/screens/clips/clip_viewer_sheet.dart`
- Modify: `lib/services/routes.dart` (`static String clips = '/clips'`), `lib/widgets/drawers_widget.dart` (item "One second a day" next to Prompts)
- Test: `test/clips_screen_test.dart`

**Interfaces:**
- Consumes: `clipEntriesList`, `clipsByDay`, `showAddClipSheet`, `ClipService.deleteClip`, `VideoNative.firstFrame` (thumbnail cached next to the clip as `<name>.jpg`, made on demand).
- Produces: route `/clips`; `ClipsScreen` with a "Make a movie" action that calls `showMovieSheet()` from Task 5 (hide the action until Task 5 lands).

- [ ] **Step 1: Write failing widget tests:** `shows thumbnail on days with clips and count line` (sums each clip's real length: a 1 s and a 3 s clip → "4 seconds this month"; use "1 second" for one); `future days are not tappable`; `tapping an empty past day opens the add sheet`; `Today's second button opens the add sheet for today`.
- [ ] **Step 2: Run** `flutter test test/clips_screen_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** Month grid Monday-first with ◀ ▶ month paging, styled like `lib/screens/streaks/` calendar code. The viewer sheet plays the clip on a loop and has Replace (opens the add sheet) and Delete (with a confirm).
- [ ] **Step 4: Run** the tests. Expected: PASS.
- [ ] **Step 5: Commit** `feat: one second a day screen`.

### Task 5: The movie

**Files:**
- Create: `lib/services/movie_plan.dart`, `lib/widgets/clips/movie_sheet.dart`, `lib/screens/clips/movie_preview_screen.dart`
- Modify: native `VideoChannel.kt` / `VideoChannel.swift` (`audioLevel`, `makeMovie`, `cancel`, progress), `pubspec.yaml` (add `gal`)
- Test: `test/movie_plan_test.dart`, `test/movie_sheet_test.dart`

**Interfaces:**
- Consumes: `clipsByDay`, `VideoNative.audioLevel/makeMovie/progress/cancel`, Task 0 `MovieDateLabel`, `MovieOutro`, `renderToPng`, `outroLength`, `outroFps`, `SyncService.instance` (`enabled`, `syncNow()`, `settled(timeout:)`).
- Produces:
  - `enum MovieRange { thisMonth, lastMonth, thisYear, custom }`; `({DateTime from, DateTime to}) movieDates(MovieRange r, DateTime now, {DateTime? from, DateTime? to})`.
  - `class MoviePlan { List<({DateTime day, String path})> clips; List<DateTime> missing; Duration length; }` (`length` = each clip's real length + outro) and `MoviePlan moviePlan(Iterable<JournalModel> clips, DateTime from, DateTime to, String mediaDir, bool Function(String path) exists, int Function(String path) durationMs)`. The sheet passes `VideoNative.durationMs`, looked up once per file.
  - `Future<MoviePlan> planWithFetch(DateTime from, DateTime to, {void Function(int missing)? onFetching})`: plans; if anything is missing and sync is on, calls `syncNow()`, waits `settled(timeout: 60 s)`, and plans again.
  - `double clipGainDb({required double rmsDb, required double peakDb})`: the even-volume rule from Global Constraints.
  - `Future<void> showMovieSheet()`.

- [ ] **Step 1: Write failing tests:**
  - `movieDates lastMonth in January is December of last year`
  - `moviePlan orders by date`
  - `moviePlan skips clips without a file` (`missing.length == 1`; length counts only the rest plus 2.5 s)
  - `fetches missing clips before skipping` (fake sync makes the file appear → `missing` is empty and `syncNow` was called once)
  - `no sync when sync is off`
  - `clipGainDb`: `rms -30 peak -10 → +10`; `rms -8 peak -1 → -12`; `rms -40 peak -4 → +3` (peak limit); `rms -10 peak 0 → -10`; `rms -60 → 0`; `rms -45 peak -30 → +12` (clamp)
  - widget `sheet shows clip count and length` ("12 clips · 14.5 seconds" for twelve 1 s clips plus the outro; a 1 s and a 3 s clip → "2 clips · 6.5 seconds"); `Make is disabled with no clips`; `shows fetching line while syncing`
- [ ] **Step 2: Run** `flutter test test/movie_plan_test.dart test/movie_sheet_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement Dart.** The sheet has range chips, a date-range picker for Custom, the Portrait/Landscape segmented button, and a Keep sound switch. It shows the count line, "Fetching N clips…" while `planWithFetch` syncs, and "N days skipped (video not on this phone yet)" when some are still missing. Make:
  1. renders each date label PNG at the clip's fitted picture size (the native side places it at the bottom of the picture rectangle, not the frame);
  2. renders `outroLength × outroFps` outro frames to a temp dir;
  3. gets `audioLevel` per clip and turns it into `clipGainDb` (0 when null or keepSound is off);
  4. calls `makeMovie` under a progress dialog with Cancel, then pushes `MoviePreviewScreen(path)`.

  The preview plays the movie with **Save to phone** (`Gal.putVideo(path, album: 'Chirp Journal')`, after `Gal.requestAccess`) and **Share** (`SharePlus` `XFile`). It deletes the movie and temp PNGs in `dispose`. The movie file is `cache/chirp_movie_<millis>.mp4`.
- [ ] **Step 4: Implement native.**
  - **Android `audioLevel`:** `MediaExtractor` + `MediaCodec` decode to PCM, then RMS and peak in dBFS.
  - **Android `makeMovie`:**
    - Build one `EditedMediaItemSequence`. Each item gets `Presentation.createForWidthAndHeight(w, h, LAYOUT_SCALE_TO_FIT)` and an `OverlayEffect` with a `BitmapOverlay` of its label, placed at the bottom of the fitted picture.
    - Gain goes in a `ChannelMixingAudioProcessor` (identity matrix `scaleBy(10^(gainDb/20))`). With keepSound off, use `setRemoveAudio(true)`.
    - `Composition.Builder(...).experimentalSetForceAudioTrack(true)` handles clips without audio.
    - Encode the outro frames to `outro.mp4` first: `MediaCodec` H.264 with an input Surface drawing each PNG, plus silent AAC, muxed with `MediaMuxer`. Add it as the last item.
    - Report progress with `Transformer.getProgress` every 250 ms.
  - **iOS:**
    - `audioLevel` with `AVAssetReader` (float PCM).
    - Re-render each clip's audio with its gain into a temp `.m4a` (`AVAssetReader` → multiply → `AVAssetWriter` AAC), because `AVAudioMix` volume can't go above 1.0.
    - `AVMutableComposition` places video plus gained audio back to back (an empty audio range when a clip has none). Add the outro from `AVAssetWriter` + `AVAssetWriterInputPixelBufferAdaptor` over the PNG frames.
    - `AVMutableVideoComposition` layer instructions handle aspect-fit. `AVVideoCompositionCoreAnimationTool` adds each label as a `CALayer` image shown only in its clip's time range.
    - `AVAssetExportSession` exports, with `progress` reported on a timer.
- [ ] **Step 5: Run** the tests (PASS) and `flutter build apk --debug`.
- [ ] **Step 6: Commit** `feat: make, save and share a one-second-a-day movie`.

### Task 6: Daily clip reminder

**Files:**
- Modify: `lib/services/notification_planner.dart`, `lib/services/notifications.dart` (prefs storage, `planNotifications` call site, tap payload), `lib/screens/settings/notifications.dart`, `lib/services/app_actions.dart`
- Test: `test/notification_planner_test.dart`, `test/clip_reminder_settings_test.dart`

**Interfaces:**
- Produces: `NotificationPrefs` gains `clipEnabled` (false), `clipHour` (20), `clipMinute` (0) in the constructor, `copyWith` and `anyEnabled`. `NotificationKind.clip`; id base `_clipIdBase = 4000` (added to `isPlannedNotificationId`). `planNotifications` gains `Iterable<DateTime> clipDays = const []`. `const String clipReminderPayload = 'reminder_clip'`. Copy: title "One second a day", body "Catch today's second".
- `AppActions` handles `clipReminderPayload` (and `quickTodaysClip` from Task 7) by calling `showAddClipSheet(today)` once the journal is ready.

- [ ] **Step 1: Write failing tests:** `clip reminder planned daily at chosen time` (14 days, 20:00, kind clip, ids from 4000); `no clip reminder today once today has a clip`; `clip reminder off by default`; `isPlannedNotificationId covers clip ids`. Widget: `clip reminder switch and time picker` (turn on → time row appears showing "8:00 PM").
- [ ] **Step 2: Run** `flutter test test/notification_planner_test.dart test/clip_reminder_settings_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** Store prefs under the same storage and key pattern the daily reminder uses. Pass `clipDays` from `clipEntriesList`. Replan where the other reminders replan, and after `ClipService.saveClip/deleteClip`. In settings, add a section under the daily reminder: a switch "One second a day reminder" and a time row using the same time picker the daily reminder uses.
- [ ] **Step 4: Run** the tests plus all of `test/notification_planner_test.dart`. Expected: PASS. The plan comment's iOS 64-pending limit: 3 × 14 + 1 = 43, so update the comment.
- [ ] **Step 5: Commit** `feat: daily one-second-a-day reminder`.

### Task 7: Today's second shortcut and Android widget

**Files:**
- Modify: `lib/config/quick_actions.dart`, `lib/services/app_actions.dart`, `pubspec.yaml` (add `home_widget`), `android/app/src/main/AndroidManifest.xml`
- Create: `lib/services/home_widget_sync.dart`, `android/app/src/main/kotlin/<pkg>/CaptureWidgetProvider.kt`, `android/app/src/main/res/layout/capture_widget*.xml` (sizes), `res/xml/capture_widget_info.xml`, drawables for the 5 icons (vector, from the Material icons the app already shows)
- Test: `test/quick_actions_test.dart` (create if missing), `test/home_widget_sync_test.dart`

**Interfaces:**
- Produces: `const String quickTodaysClip = 'todays_clip'`, the 5th item `ShortcutItem(type: quickTodaysClip, localizedTitle: "Today's second")` (after Voice, before Rant). `HomeWidgetSync.update({required bool hasClipToday})` saves `has_clip_today` and calls `HomeWidget.updateWidget(androidName: 'CaptureWidgetProvider')`. It does nothing on iOS.
- Widget buttons send the URIs `chirp://action/<type>` with the existing shortcut types (`new_entry`, `new_photo_entry`, `new_video_entry`, `new_voice_entry`, `todays_clip`). The app reads them through `HomeWidget.initiallyLaunchedFromHomeWidget()` and `widgetClicked`, then sends them to `AppActions.handle(type)`. They then take the same path as shortcuts, including the duplicate guard and waiting for sign-in.

- [ ] **Step 1: Write failing tests:** `Today's second is fifth shortcut`; `widget uri maps to action type` (`chirp://action/todays_clip` → `'todays_clip'`, unknown → null); `update writes has_clip_today`, with `HomeWidget` mocked via its method channel.
- [ ] **Step 2: Run** `flutter test test/quick_actions_test.dart test/home_widget_sync_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.** Widget: `minResizeWidth` 1 cell, default 4×1, `resizeMode horizontal`. The provider picks the layout from `OPTION_APPWIDGET_MIN_WIDTH`: 1, 2, 3, 4 or 5 buttons from the start of the list. Colours: `@android:color/system_accent1_100` / `system_neutral1_900` with values-v31 and values-night-v31, plus a plain fallback below 31. The Today's second button shows a check badge when `has_clip_today` is true. Call `HomeWidgetSync.update` after clip changes, on journal open and on resume (a new day clears the tick), and on sign-out with false.
- [ ] **Step 4: Run** the tests (PASS) and `flutter build apk --debug`.
- [ ] **Step 5: Commit** `feat: Today's second shortcut and capture widget`.

### Task 7b: Share to Chirp (Android)

**Files:**
- Create: `lib/services/share_intake.dart`, `android/app/src/main/kotlin/com/example/magpie_journal/ShareChannel.kt`
- Modify: `android/app/src/main/AndroidManifest.xml` (two `intent-filter`s on `.MainActivity`: `SEND` and `SEND_MULTIPLE`, category `DEFAULT`, mime types `text/plain`, `image/*`, `video/*`, `audio/*`), `MainActivity.kt` (register the channel, pass `onNewIntent`), `lib/services/app_actions.dart` (a pending share slot flushed in `journalReady`), `lib/main.dart` (start `ShareIntake`)
- Test: `test/share_intake_test.dart`

**Interfaces:**
- Consumes: `savePickedFiles`, `attachMedia`, `NewEntries.mark`, `JournalEntriesController.saveEntriesToLocalStorage`, `openEntry`, `_placeNewMediaEntry` (make it public as `placeNewMediaEntry` in `app_actions.dart`), `AppActions.journalReady`.
- Produces:
  - `class SharedFile { String path; String mime; }`, `class SharedPayload { String? text; String? subject; List<SharedFile> files; bool get isEmpty; }`.
  - `String? sharedBodyText(String? text, String? subject)`: the subject on its own first line unless the trimmed text already starts with it; null when both are empty.
  - `String sharedDeltaJson(String body)`: Quill delta JSON with each `http(s)://` address given the `link` attribute, ending in `\n`.
  - `FileSelectType? selectTypeForMime(String mime)`: `image/*` → `image`, `video/*` → `video`, `audio/*` → `audio`, else null.
  - `class ShareIntake` (`ShareIntake.instance`): `start()` sets the method-call handler on channel `chirp/share` (native calls `shared` with the payload map) and asks for `initialShare` once. `Future<JournalModel?> createEntry(SharedPayload p)` builds the entry: body from `sharedBodyText`, media grouped by kind through `savePickedFiles`, skipped count returned for the snackbar; returns null (and makes nothing) when nothing could be read.
  - `AppActions.handleShare(SharedPayload p)`: held like `_pending` until the journal is ready (one pending share, a newer one replaces it), then `createEntry`, `NewEntries.mark`, save, `placeNewMediaEntry` when it has photos, `openEntry`, and `Analytics.logEntryCreate(buttonClicked: NewEntryButtonType.share)` (add the enum value).
- Native `ShareChannel.kt`: `handle(intent)` from `onCreate`/`onNewIntent`; returns early for `FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY` and for actions other than `SEND`/`SEND_MULTIPLE`. Reads `EXTRA_TEXT`, `EXTRA_SUBJECT`, `EXTRA_STREAM` (single `Uri` or `ArrayList<Uri>`, with `ClipData` as a fallback). Copies each URI to `cacheDir/shared/<millis>_<n>.<ext>` on a background thread (extension from `MimeTypeMap`, mime from `contentResolver.getType`); unreadable URIs are left out and counted as `failed`. Then posts `{text, subject, files: [{path, mime}], failed}` on the main thread and sets `intent.action = null` so the share isn't read again. Before Dart asks (`initialShare`), the payload is held.

- [ ] **Step 1: Write failing tests:** `sharedBodyText puts the subject first` (`("https://x.io", "Title")` → `"Title\nhttps://x.io"`); `sharedBodyText skips a subject the text starts with`; `sharedDeltaJson links web addresses` (`"see https://x.io now"` → three ops, the middle one with `{"link": "https://x.io"}`); `selectTypeForMime` cases (`image/jpeg`, `video/mp4`, `audio/ogg`, `application/pdf` → null); `share makes one entry with text and media` (two images and a video → `images.length == 2`, `videos.length == 1`, body set, `NewEntries` marked, opened once); `share with nothing readable makes no entry`; `cold start share waits for journal` (handled before `JournalEntriesController` is registered → no entry until `journalReady`); `share is handled once` (the same payload delivered, then `journalReady` called twice → one entry).
- [ ] **Step 2: Run** `flutter test test/share_intake_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the Dart files and the native channel above.
- [ ] **Step 4: Run** the tests (PASS) and `flutter build apk --debug`. On the Pixel_8 emulator, share to Chirp: a link from Chrome, one photo and three photos from Photos, a video, a voice recording (or `adb shell am start -a android.intent.action.SEND -t text/plain --es android.intent.extra.TEXT "..." -n <pkg>/.MainActivity`), with Chirp closed, in the background and open; then rotate and reopen from Recents and check there's no second entry.
- [ ] **Step 5: Commit** `feat: share text and media from other apps into a new entry`.

### Task 8: Dictation

**Files:**
- Create: `lib/services/dictation.dart`, `android/app/src/main/kotlin/<pkg>/DictationChannel.kt`, `ios/Runner/DictationChannel.swift`, `lib/widgets/dictation/dictation_bar.dart`, `lib/screens/settings/dictation_settings.dart`
- Modify: `lib/screens/journal/journal_text_edit_toolbar.dart` (mic `QuillToolbarCustomButton` next to the existing custom button at line 67), `lib/screens/settings/settings.dart` (a "Dictation" row), `ios/Runner/Info.plist` (`NSSpeechRecognitionUsageDescription`: "Chirp turns your words into text on this phone. Nothing is sent anywhere.")
- Test: `test/dictation_test.dart`, `test/dictation_bar_test.dart`

**Interfaces:**
- Produces:
  - `enum DictationUnavailable { oldAndroid, noOfflineModel, noPermission, notSupported }`.
  - `abstract class Dictation { Future<DictationUnavailable?> check(String locale); Future<List<String>> locales(); Future<void> start(String locale); Future<void> stop(); Stream<String> get partial; Stream<String> get finals; Future<bool> canDownloadModel(String locale); Future<void> downloadModel(String locale); }`. This is the seam for Phase 6 Whistle.
  - `class PlatformDictation implements Dictation` over channel `chirp/dictation` (EventChannel `chirp/dictation/events` sends `{type: partial|final|end|error, text}`).
  - `Dictation dictation = PlatformDictation()` as a replaceable global for tests.
  - Locale pref `dictationLocale` in GetStorage (null = phone language).
- Decision: native channel, not `speech_to_text`. That plugin's Android `onDevice` sets `EXTRA_PREFER_OFFLINE`, which is a preference and not a guarantee, so it fails the spec's anti-goal.
- Android: `SpeechRecognizer.isOnDeviceRecognitionAvailable` and `createOnDeviceSpeechRecognizer` (API 31+; below that, `oldAndroid`). `checkRecognitionSupport` and `triggerModelDownload` on API 33+. Use partial results and restart on each `onResults` while listening. Stop after 5 s of silence (`EXTRA_SPEECH_INPUT_COMPLETE_SILENCE_LENGTH_MILLIS` 5000, plus a Dart-side 5 s timer as backup). iOS: `SFSpeechRecognizer(locale:)`; if `supportsOnDeviceRecognition` is false, return `noOfflineModel`. Set `requiresOnDeviceRecognition = true` on the request and feed it from `AVAudioEngine`.

- [ ] **Step 1: Write failing tests** with a fake `Dictation`: `mic explains when unavailable` (check returns `oldAndroid` → dialog text contains "Android 12"; no `start` call); `finals are inserted at the cursor` (QuillController with "Hello |" → "Hello it was sunny"); `partial text shows in bar and clears on final`; `editor closing stops dictation`; `offers model download when canDownloadModel`.
- [ ] **Step 2: Run** `flutter test test/dictation_test.dart test/dictation_bar_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement** the Dart interface, toolbar mic (it pulses while listening via `flutter_animate`), `DictationBar` above the keyboard, `dictation_settings.dart` (lists `locales()`, "Phone language" first), and both native channels. Ask for mic permission with `permission_handler` as voice notes do; on denial show `noPermission`.
- [ ] **Step 4: Run** the tests (PASS) and `flutter build apk --debug`.
- [ ] **Step 5: Commit** `feat: on-device dictation in the editor`.

### Task 9: Docs, final review, verification

**Files:**
- Modify: `docs/ROADMAP.md` (Phase 4 → done, tested on Pixel_8 emulator), `CLAUDE.md` (key files: `clips.dart`, `clip_service.dart`, `movie_plan.dart`, `video_native.dart`, `dictation.dart`, `home_widget_sync.dart`, `share_intake.dart`, `lib/screens/clips/`, and the clip line in the Storage/Sync notes), `docs/ARCHITECTURE.md` (native channels, including `chirp/share`)

- [ ] **Step 1:** Update the docs above.
- [ ] **Step 2:** Run `flutter analyze` (no new issues) and `flutter test` (all pass).
- [ ] **Step 3:** One final review of the whole branch with superpowers:requesting-code-review. Fix what it finds.
- [ ] **Step 4:** On the Pixel_8 emulator (`flutter run`, never `--uninstall`): add a clip by recording, by gallery and from an entry; replace and delete; streak credit; make a portrait and a landscape movie (a loud and a quiet clip play at about the same level, dates sit inside each clip, outro at the end), a range with a clip not yet synced, then save and share; reminder fires and opens today's sheet; add the widget, tap each button, check the tick; share a link, photos and a video to Chirp (closed and open); dictation's unavailable path (the emulator may lack an offline model). Close any ports opened.
- [ ] **Step 5:** Run `graphify update .`, then commit `docs: Phase 4 capture anywhere`.
