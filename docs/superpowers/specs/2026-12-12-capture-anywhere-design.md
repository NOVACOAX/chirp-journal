# Phase 4: capture anywhere

Date: 2026-12-12. Roadmap section: Phase 4.

## Intent

Make it quick to catch a day without opening the journal first: a
home-screen widget, one second of video a day that becomes a movie,
dictation that never sends audio off the phone, and sharing text or media
from other apps straight into a new entry.

The user's words on the movie: it's "for sharing and keeping". So the movie
must be easy to save to the phone and share, and the clips must be kept
safely so the movie can be made again at any time, on any phone.

## Goals

1. **One second a day.** Record or pick one second of video for any day up to
   today. Clips are kept and synced like other journal media. Make a movie
   from a date range, preview it, save it to the phone's gallery and share it.
   A clip counts as a written day for streaks. A daily clip reminder with an
   on/off switch and a time.
2. **Home-screen widget (Android).** One widget with buttons: New entry,
   Photo, Video, Voice, Today's second. Plus a "Today's second" app shortcut.
3. **Dictation.** A mic button in the editor that types what you say, using
   the phone's on-device recognizer only.
4. **Share to Chirp (Android, added 2026-12-12 at the user's request).**
   Other apps can share text, photos, videos or audio to Chirp. That makes a
   new entry and opens it.

## Non-goals

- iOS home-screen widget and iOS share extension: both need App Groups, and
  there is no Apple developer account. iOS keeps its app shortcuts.
- A bundled speech model. Cactus Compute's Whistle (below) comes in Phase 6.
- Music, transitions or filters in the movie (no transitions for now: clips
  cut straight from one to the next).
- Image or video analysis of clips and entry media: Cactus Compute's Mirage,
  Phase 6.

## Anti-goals (a failure even if it works)

- Any audio sent off the phone for dictation. No cloud fallback, ever: if
  on-device recognition isn't available, the mic button says so and does
  nothing else.
- Clips cluttering Home, Media, Calendar, search or On This Day.
- A movie that needs the network to make.
- A shared item that is lost or saved twice: rotating the phone or reopening
  Chirp from Recents must not make a second entry.

## Constraints

- `ffmpeg_kit` is retired. Video work uses native APIs through one small
  platform channel: Media3 Transformer on Android, AVFoundation on iOS.
- minSdk is 28. Android's guaranteed on-device recognizer
  (`SpeechRecognizer.createOnDeviceSpeechRecognizer`) needs API 31.
- Older app versions treat an unknown `kind` as a normal entry (rule from
  Phase 3.4), so they will show clip entries as video-only entries. Accepted,
  as it was for private entries.
- Testing: Pixel_8 emulator; iOS is a simulator build only.

## Approaches

**Where clips live** (my call; the user handed over the how):

- **A. A `clip` field on that day's entry.** Every clip needs an entry, so
  clip-only days make empty-looking entries on Home and count as streak days.
  It also gets muddled when a day has several entries.
- **B. A separate Hive box plus a sync record like `stats-letgo`.** Clean,
  but the sync engine only moves media for entries, so this needs new sync
  and backup code.
- **C. A clip is an entry with `kind: 'clip'` (chosen).** Sync, tombstones,
  media by MD5, media cleanup, backup and import all work as they are. The
  app filters clip entries out of every journal view, the same way private
  entries are filtered today.

**Making the movie:** native APIs (chosen, as the roadmap says) instead of a
fork of ffmpeg_kit or making it on the server. Native APIs mean no big binary
and it works offline.

**Dictation:** the platform recognizer in on-device mode (chosen for Phase 4)
instead of a bundled model. Looked into Cactus Compute's **Whistle**
(huggingface.co/Cactus-Compute/whistle, Apache 2.0, released 2026-10-02): a
16.9 MB CPU speech-to-text model, 16 kHz mono, seven languages (en, de, fr,
es, it, nl, pl), word timestamps, beats Whisper base on several benchmarks. It
runs on the Cactus runtime (`.cact` files) shared with Needle, so it fits with
the Phase 6 local-AI work; there is no official Flutter package yet, so it
needs a native binding. User's decision: Whistle is added in Phase 6, where it
can replace or back up the platform recognizer (it also works below Android
12 and for languages the phone has no offline model for). Phase 4 keeps the
dictation code behind a small `Dictation` interface so Whistle can slot in.

## Design

### 1. Clip entries

- `kind == 'clip'`, `date` = the day it belongs to, `videos` = one file name
  (`clip_<yyyy-mm-dd>_<random>.mp4`), no text, mood or prompt. No new
  HiveField.
- `JournalEntriesController` puts clip entries in their own reactive list,
  kept out of both the live list and the private list. Home, Media, Calendar,
  search, On This Day, pinned, PDF, map, moods, the mood prompt and "Find
  places from your photos" never see them. `findEntry` still finds them.
- **Streaks:** a clip entry counts as a written day (user's decision). It goes
  through `writtenDays` like any entry, with the same on-time rule (made no
  later than the end of the second day after the day it's for), so a clip
  added for a missed day within 2 days repairs the streak like an entry does.
  `StreakService` re-checks when a clip is saved or arrives by sync, so the
  usual moments show. Badges that count entries or words don't count clips;
  only day-based ones (streak length) are affected.
- At most one clip per day. If sync leaves two for the same day (two phones),
  the screen shows the one with the newest `updatedAt`. Replacing or deleting
  a day's clip deletes the others for that day too (tombstones).
- Pure-Dart helpers in `lib/services/clips.dart`: clip for a day, days with
  clips in a range, ordered clips for a movie.

### 2. Adding a clip

From the One second a day screen, or from the widget or shortcut (which go
straight to today):

1. A sheet: **Record**, **Choose from gallery**, **From this day's entries**
   (only shown when that day has entry videos).
2. Record uses the camera through `image_picker` (max 10 s). Gallery uses the
   existing picker.
3. **Trim screen:** the video loops a window as long as the clip length
   setting (below), or the whole video when it's shorter than that. You drag
   the window along a strip of frame thumbnails. Sound plays and can be muted
   for preview only. Save, Cancel.
4. Save trims natively to that length (H.264/AAC MP4, keeps the source
   resolution, capped at 1080p) into the media folder, then saves the clip
   entry. Sources shorter than 1 s are refused with a message.

**Clip length setting (user's decision):** Settings › One second a day has a
slider for how long each day's clip is, 1 to 5 seconds in whole seconds,
default 1. It applies to clips saved from then on; clips already saved keep
their length, and a movie can mix lengths. My calls: it's a per-phone setting
(not synced), the feature keeps the name "One second a day", and the clip
reminder's switch and time stay in Settings › Notifications.

### 3. One second a day screen (`/clips`)

A drawer item, "One second a day":

```
 One second a day                    [Make a movie]
 ◀  December 2026  ▶
 M   T   W   T   F   S   S
 [▣] [▣] [ ] [▣] [▣] [ ] [▣]     ▣ = first-frame thumbnail
 [▣] [ ] [▣] [▣] [▣] [▣] [·]     · = today, no clip yet
 ...
 23 seconds this month
              ( + Today's second )
```

- Tapping a day with a clip plays it on a loop in a sheet with Replace and
  Delete. Tapping an empty past day or today opens the add sheet. Future days
  can't be tapped.

### 4. The movie

- **Make a movie** sheet: range (This month, Last month, This year, Custom
  dates), shape (Portrait 1080×1920 or Landscape 1920×1080, default
  Portrait), **Keep sound** (on). It shows the clip count and how long the
  movie will be. (My call: dates are always on, as the user said the movie
  should have them, so there is no Show dates switch.)
- **Missing clips:** a clip whose video isn't on this phone yet (sync hasn't
  fetched it) is fetched first. When sync is on, the sheet runs a sync and
  waits for it (with a "Fetching N clips…" line, up to 60 s), then checks
  again. Only clips still missing after that are skipped, and the sheet says
  how many.
- The native `makeMovie` joins the clips in date order with hard cuts (no
  transitions, no music; the clips' own sound). Each clip is fitted to the
  shape with black bars. Progress is shown. Clips without an audio track must
  not break the join (silent audio is filled in).
- **Even volume (user's decision):** loud clips are turned down and quiet ones
  up, so the movie plays at one level. Each clip's loudness (RMS and peak) is
  measured natively. The gain moves it to a target of −20 dBFS RMS, kept
  between −20 dB and +12 dB, and never so much that the peak goes over
  −1 dBFS. Near-silent clips (RMS under −50 dBFS) aren't boosted, so hiss
  doesn't get loud. The rule is pure Dart; native code applies it.
- **Date on each clip (user's decision):** a small date at the bottom, inside
  the clip's picture (not on the black bars), e.g. "12 Dec 2026".
- **Outro (user's decision):** the movie ends with a short Chirp Journal
  outro (about 2.5 s, silent).
- **The date label and the outro are designed first**, before any movie code:
  mockups are shown to the user and approved. My proposal to react to: the
  date in white with a soft shadow, about 3% of the frame height, centred.
  The outro on the app's paper colour (#fdfcfb, or #252813 in dark mode) with
  Nib, "Chirp Journal", and the range and length ("December 2026 · 31
  seconds"), fading in. Both are drawn in Flutter and rendered to images, so
  they look the same on Android and iOS and match the app.
- **Preview screen**: plays the movie, then **Save to phone** (gallery, album
  "Chirp Journal") and **Share** (`share_plus`). The movie file stays in cache
  and is deleted when the screen closes. Keeping means the gallery copy, plus
  the clips staying in the journal so the movie can be made again.

### 4b. Daily clip reminder

- Settings › Notifications gets **One second a day reminder**: an on/off
  switch (off by default) and a time (default 20:00), next to the existing
  daily reminder.
- It's planned by `notification_planner.dart` like the other reminders: it
  fires each day at that time, unless today already has a clip. Text: "Catch
  today's second" (copy can be polished).
- Tapping it opens the add sheet for today (payload `reminder_clip`, handled
  through `AppActions` like the shortcut).
- Saving a clip for today cancels today's reminder; replanning follows the
  same triggers the other reminders use.

### 5. Native channel `chirp/video`

- `trim(src, startMs, lengthMs, dst)` → a clip of that length.
- `audioLevel(path)` → RMS and peak in dBFS, or none when there's no audio.
- `makeMovie(clips: [{path, labelPng, gainDb}], outroFramesDir, width,
  height, keepSound, dst)`, with progress events, plus `cancel`.
- `firstFrame(path)` for thumbnails, unless the existing thumbnail code is
  enough.
- Android: Media3 Transformer (`ClippingConfiguration`, `Composition` with
  one `EditedMediaItemSequence`, `Presentation` scale-to-fit, a
  `BitmapOverlay` for each date, `ChannelMixingAudioProcessor` for each
  clip's gain, a forced audio track; the outro frames encoded with
  `MediaCodec` and added last). iOS: `AVMutableComposition`,
  `AVMutableVideoComposition` with `AVVideoCompositionCoreAnimationTool` for
  dates, each clip's audio first re-rendered with its gain through
  `AVAssetReader`/`AVAssetWriter` (`AVAudioMix` can't go above 1.0), the
  outro written with `AVAssetWriter`, then `AVAssetExportSession`.

### 6. Widget and shortcut

- New app shortcut **Today's second**, fifth in the list (after Voice).
  `AppActions` gets a `clip` action that opens the add sheet for today.
- Android widget with `home_widget`: a resizable row of round buttons (New
  entry, Photo, Video, Voice, Today's second). Default 4×1. At narrower sizes
  it shows fewer buttons, taken from the start of the list. It uses Material
  You system colours on Android 12+, follows light and dark mode, and shows a
  tick on Today's second once today has a clip (the app updates the widget
  when clips change). Each button opens the app through the same `AppActions`
  path the shortcuts use. Tapping while signed out lands on Welcome, as
  shortcuts do now.

### 7. Dictation

- A mic button in the editor toolbar, so normal entries, rants and tea all get
  it. Tap to start; the button pulses. A small bar above the keyboard shows the
  words as they are heard. Final phrases are inserted at the cursor. It stops
  on tap, after about 5 s of silence, or when the editor closes.
- On-device only. Android: API 31+ on-device recognizer. iOS:
  `requiresOnDeviceRecognition = true`, and only when
  `supportsOnDeviceRecognition` is true. Below API 31, or when the phone's
  language has no offline model, tapping the mic explains why. On API 33+ it
  offers to download the model (`triggerModelDownload`).
- Language: the phone's language. Settings › Dictation lists the on-device
  languages to pick another.
- The editor talks to a small `Dictation` interface (start, stop, partial and
  final text, availability), so Phase 6 can add a Whistle-backed version.
- Use `speech_to_text` only if its on-device mode is guaranteed on-device on
  both platforms. Otherwise add the speech calls to the native channel.
- Permissions: microphone (already asked for voice notes). iOS also needs
  `NSSpeechRecognitionUsageDescription`.

### 8. Share to Chirp (Android)

- Chirp shows in Android's share sheet for text (`text/plain`, which covers
  links), images, videos and audio, one item or several (`ACTION_SEND` and
  `ACTION_SEND_MULTIPLE`). Other types (PDFs, contacts, files) aren't
  offered, so Chirp doesn't show for them.
- Everything shared at once becomes **one new normal entry**, dated now, and
  opens in the editor over whatever screen is showing (`openEntry`), so an
  open rant or settings screen stays underneath. It's marked new
  (`NewEntries`), so leaving it asks for a mood like any new entry, and an
  entry left with nothing in it isn't kept (rule from 3.3). It's a normal
  entry, so it counts for streaks.
- **Text** becomes the body. A subject the sender adds (`EXTRA_SUBJECT`, e.g.
  a page title) goes first on its own line, unless the text already starts
  with it. Web addresses in the text get Quill's `link` attribute, so they
  open from the entry.
- **Media** is copied into the media folder straight away (the sending app's
  permission to read it can end when that app closes) and listed on the entry
  as picked media is (`savePickedFiles`, `attachMedia`). A mix of kinds goes
  into the matching lists. The place comes from photo GPS, else the phone,
  as the photo shortcut does, and only when Save places is on.
- **Timing:** works whether Chirp was closed, in the background or open. On a
  cold start the share waits for the journal to open, like a shortcut. While
  signed out, Welcome shows and the share waits for sign-in during this run of
  the app; if the app closes first it's dropped. The app lock shows first when
  it's on.
- Files that can't be read are skipped, with a snackbar ("Couldn't add 1 of
  the shared files"). If nothing at all could be read, no entry is made.
- **Native side (my call):** a small `chirp/share` channel in `MainActivity`
  rather than `receive_sharing_intent`, which would be another plugin reading
  the same launch intent as quick actions and the widget. It reads the intent
  in `onCreate` and `onNewIntent`, ignores launches from Recents
  (`FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY`), copies `content://` items to the
  cache off the main thread, hands Dart `{text, subject, files: [{path,
  mime}]}`, then clears the intent so it's read once.

## Build steps

1. Clip entry kind, filtering out of every view, helpers in `clips.dart`, and
   tests.
2. Native channel: `trim` and thumbnails (Android, then iOS).
3. Add-clip sheet, trim screen, clip length setting.
4. One second a day screen, drawer item, route; clips count for streaks.
5. Design the date label and outro and get them approved (first step of the
   movie work), then `makeMovie` native with even volume, fetching missing
   clips, movie sheet, preview, save and share.
5b. Daily clip reminder: settings, planner, tap handling.
6. Today's second shortcut and `AppActions` handler; Android widget.
7. Dictation: mic button, live bar, Settings › Dictation, offline checks.
7b. Share to Chirp: intent filters, `chirp/share` channel, entry from the
   shared text and media.
8. Docs: ROADMAP Phase 4 (and Phase 6 notes for Whistle and Mirage),
   CLAUDE.md key files, ARCHITECTURE.
9. Final review, then `flutter analyze`, `flutter test`, and checks on the
   Pixel_8 emulator.

## Left to the builder

- The exact widget layout XML and button icons (use the app's existing
  icons).
- Whether `speech_to_text` meets the on-device guarantee (see 7).
- The gallery saving package: use `flutter_image_gallery_saver` if it saves
  video, otherwise `gal`.
- The emulator may have no on-device speech model; if so, check dictation's
  "not available" path there and leave the real test for a phone.
