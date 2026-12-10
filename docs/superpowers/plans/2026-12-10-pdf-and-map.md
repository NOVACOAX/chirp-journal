# PDF Export and Map Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Share one entry or export a date range as a printable PDF, save places on entries (from the phone and from photos), and show entries on a clustered open-source map.

**Architecture:** PDF work is split into a pure Delta→PDF converter, a pure "what prints" model, and a document builder that turns both into `pdf` widgets; a sheet picks options and a preview screen shares/prints. Places go through one `Places` service that wraps `geolocator`/`geocoding` behind an injectable `LocationSource`, so new-entry stamping, photo fill and the backfill are testable without a device. The map is a `maplibre_gl` screen over a GeoJSON source built by a pure function.

**Tech Stack:** Flutter, GetX, Hive, `pdf` + `printing` (existing), `maplibre_gl`, `geolocator`, `geocoding`, `image` (promote from transitive to direct), GetStorage.

**Spec:** `docs/superpowers/specs/2026-12-10-pdf-and-map-design.md`

## Global Constraints

- Android + iOS only. Manual checks on the Pixel_8 emulator (`adb emu geo fix <lon> <lat>`). Don't run `flutter test` on a physical phone (it uninstalls the app).
- No new `JournalModel` fields. Places use `latitude` (6), `longitude` (7), `address` (8).
- New `AppData` fields: `saveLocation` HiveField 26 default `false`; `lookUpPlaceNames` HiveField 27 default `true`. Run `dart run build_runner build --delete-conflicting-outputs` after; never hand-edit `.g.dart`.
- Any entry change outside the editor goes through `JournalEntriesController.instance.saveEntriesToLocalStorage(entry)` with a single `JournalModel` (that path sets `updatedAt` and routes drafts to `DraftEntries`). Never use the bulk `List` path for edits: it keeps old `updatedAt`.
- Look entries up with `findEntry(id)`. Drafts never exported, never on the map. Private (`privacyLevel != 0`) off the map; out of exports unless "Include private entries".
- Map: `maplibre_gl` + OpenFreeMap styles, no API key. Attribution "OpenFreeMap © OpenMapTiles Data from OpenStreetMap" visible.
- PDF text must never need the network: bundled fonts only.
- Spec deviation (builder call, recorded here): read/write EXIF with the `image` package instead of `exif`; it's already in the lockfile, reads EXIF without a full decode (`decodeJpgExif`), writes GPS for test fixtures, and encodes the resized JPEGs.
- Format only files you edit (`dart format <files>`). Commit messages: conventional commits, no Co-Authored-By trailer.
- Copy (exact): settings section "Location"; switches "Save places", "Look up place names"; button "Find places from your photos"; share item "Share as PDF"; export item "Export as PDF"; sheet titles "Share as PDF" / "Export as PDF"; checkboxes "Photos", "Mood and feelings", "Place", "People", "Labels", "Include private entries"; buttons "Share", "Create PDF"; drawer item "Map"; place sheet actions "Use where I am now", "Choose on map", "Remove place".

## Review Focus

1. **An auto-placed new entry the writer leaves empty must still be thrown away.** A place is not content. Test in Task 7.
2. **A location fix that lands after the editor closed, the entry was discarded, or a rant was let go must not bring the entry back.** Stamp only if `findEntry(id)` still finds it. Test in Task 7.
3. **A photo listed on an entry but missing or unreadable on disk** must be skipped by the PDF builder, the photo fill and the backfill, never throw. Tests in Tasks 4 and 8.
4. **Accented and emoji text in a PDF** ("Café 😊 naïve") must render with glyphs, not boxes or a crash. Test in Task 4.
5. **Location permission revoked in system settings while Save places is on**: no crash, entries simply get no place, and the Location settings screen shows the switch off next time it opens. Test in Task 6.

---

### Task 1: Foundation: packages, platform config, settings fields, demo removal

**Files:**
- Modify: `pubspec.yaml` (add `maplibre_gl`, `geolocator`, `geocoding`, `image`; assets `.assets/fonts/pdf/`)
- Create: `.assets/fonts/pdf/Inter-Regular.ttf`, `Inter-Bold.ttf`, `Inter-Italic.ttf`, `Inter-BoldItalic.ttf`, `NotoEmoji-Regular.ttf`, `JetBrainsMono-Regular.ttf`, `.assets/fonts/pdf/OFL.txt`
- Modify: `android/app/src/main/AndroidManifest.xml`, `ios/Runner/Info.plist`, `android/app/build.gradle*` (only if MapLibre needs a higher `minSdk`)
- Modify: `lib/models/app_data_model.dart` (+ regenerated `.g.dart`)
- Delete: `lib/services/pdf_create.dart`; remove the `exportPDF` parameter/branch from `AppFunctions.exportJournal` in `lib/services/functions.dart`
- Test: `test/hive_migration_test.dart`

**Interfaces:**
- Produces: `AppData.saveLocation` (bool, default false), `AppData.lookUpPlaceNames` (bool, default true); font asset paths above.

- [ ] **Step 1: Write the failing test** in `test/hive_migration_test.dart`: `appData written before HiveField 26 reads saveLocation false and lookUpPlaceNames true`. Write an `AppData` with the existing adapter, then strip fields 26/27 the same way the file's existing migration tests do, read it back and `expect(data.saveLocation, isFalse); expect(data.lookUpPlaceNames, isTrue);`.
- [ ] **Step 2: Run** `flutter test test/hive_migration_test.dart`. Expected: compile failure (no such getter).
- [ ] **Step 3: Add the two fields** with doc comments, run build_runner.
- [ ] **Step 4: Add packages**: `flutter pub add maplibre_gl geolocator geocoding image`. Confirm each licence is GPL-compatible (BSD/MIT/Apache) from pub.dev and note them in the commit body.
- [ ] **Step 5: Fonts**: download Inter (static TTFs), Noto Emoji (monochrome) and JetBrains Mono from their official GitHub releases (all SIL OFL 1.1), put them in `.assets/fonts/pdf/` with `OFL.txt`, and register the folder under `flutter: assets:`.
- [ ] **Step 6: Platform**: Android `ACCESS_COARSE_LOCATION`, `ACCESS_FINE_LOCATION`. iOS `NSLocationWhenInUseUsageDescription` = "Chirp saves where you write when you turn on Save places." Raise `minSdk` only if the MapLibre build fails without it.
- [ ] **Step 7: Delete** `pdf_create.dart` and the `exportPDF` branch. `grep -rn "exportPDF\|pdf_create\|generateResume" lib test` returns nothing.
- [ ] **Step 8: Verify**: `flutter test test/hive_migration_test.dart` PASS; `flutter analyze` no new issues; `flutter build apk --debug` succeeds.
- [ ] **Step 9: Commit** `chore: add map, location and pdf packages; location settings fields`.

### Task 2: Delta → PDF converter

**Files:**
- Create: `lib/services/pdf/delta_to_pdf.dart`
- Test: `test/delta_to_pdf_test.dart`

**Interfaces:**
- Produces: `List<PdfBlock> parseDelta(String? deltaJson)` (pure, no `pdf` import) and `List<pw.Widget> renderBlocks(List<PdfBlock> blocks, PdfTextStyles styles)`.
  - `sealed class PdfBlock`: `PdfParagraph(List<PdfSpan> spans)`, `PdfHeading(int level, List<PdfSpan> spans)`, `PdfListItem(List<PdfSpan> spans, {required bool ordered, required int indent, required int number})`, `PdfCheckItem(List<PdfSpan> spans, {required bool checked, required int indent})`, `PdfQuote(List<PdfSpan> spans)`, `PdfCode(String text)`.
  - `class PdfSpan { String text; bool bold, italic, underline, strike; String? link; }`
  - `class PdfTextStyles { pw.TextStyle body, h1, h2, h3, code; PdfColor accent; }`

- [ ] **Step 1: Write failing tests** for `parseDelta`:
  - `plain lines become paragraphs`: `[{"insert":"a\nb\n"}]` → two `PdfParagraph`s with text `a`, `b`.
  - `inline attributes map to span flags`: bold/italic/underline/strike/link each set the right field.
  - `header attribute on the newline makes a heading` (levels 1–3).
  - `ordered list numbers restart after a non-list block and count per indent`: three ordered items, a paragraph, two items → numbers 1,2,3,1,2; nested `indent:1` item gets its own count.
  - `checklist checked/unchecked`: `list: checked` / `list: unchecked`.
  - `blockquote and code-block`: consecutive code-block lines join into one `PdfCode` with `\n`.
  - `unknown embeds and attributes fall back to text`: `{"insert":{"image":"x"}}` dropped, `{"attributes":{"color":"#f00"}}` ignored, no throw.
  - `null, empty, malformed JSON return []`: `parseDelta(null)`, `parseDelta('')`, `parseDelta('{not json')`.
- [ ] **Step 2: Run** `flutter test test/delta_to_pdf_test.dart`. Expected: FAIL (not defined).
- [ ] **Step 3: Implement `parseDelta`.** Walk ops; buffer spans until an insert's `\n`, where the newline's attributes decide the block type (Quill puts block attributes on the newline). Reuse `lib/services/quill_json.dart` for decoding if it already exposes a safe decoder.
- [ ] **Step 4: Implement `renderBlocks`.** `pw.RichText` per block; headings use the `h*` styles; list bullets "•" / "N." indented 14 pt per level; checklist draws a 9 pt box (tick drawn as a path when checked); quote gets a 2 pt left bar in `accent`; code uses the `code` style on a light grey box; links use `pw.UrlLink`.
- [ ] **Step 5: Add a render test**: `renderBlocks builds a document without throwing for every block type`. Add the widgets to a `pw.Document` page and `await doc.save()`; expect bytes start with `%PDF`.
- [ ] **Step 6: Run tests.** Expected: PASS.
- [ ] **Step 7: Commit** `feat: convert entry text to pdf blocks`.

### Task 3: PDF options and export selection

**Files:**
- Create: `lib/services/pdf/pdf_options.dart`
- Test: `test/pdf_options_test.dart`

**Interfaces:**
- Produces:
  - `enum PdfJob { share, export }`
  - `class PdfOptions { bool photos, mood, place, people, labels, includePrivate; Map<String,bool> toJson(); factory PdfOptions.fromJson(Map?, PdfJob job); factory PdfOptions.defaults(PdfJob job); }`
  - `PdfOptions loadPdfOptions(PdfJob job)` / `Future<void> savePdfOptions(PdfJob job, PdfOptions o)`: GetStorage keys `pdfShareOptions`, `pdfExportOptions`.
  - `List<JournalModel> selectEntriesForExport(Iterable<JournalModel> all, {required DateTime from, required DateTime to, required bool includePrivate})`: inclusive local days, oldest first.
  - `enum ExportRange { thisMonth, thisYear, all, custom }` and `({DateTime from, DateTime to}) rangeFor(ExportRange r, DateTime now, {DateTimeRange? custom, DateTime? earliest})`.

- [ ] **Step 1: Write failing tests:**
  - `share defaults leave place, people and labels off`: `PdfOptions.defaults(PdfJob.share)` → photos true, mood true, place/people/labels false, includePrivate false.
  - `export defaults turn everything on except private`.
  - `fromJson fills missing keys from the job defaults` (`{'photos': false}` for share → photos false, place still false).
  - `selectEntriesForExport keeps the range inclusive and sorts oldest first`: entries on 31 Jan 23:59, 1 Feb 00:00, 28 Feb 23:59, 1 Mar → Feb range returns the middle two, ascending.
  - `selectEntriesForExport drops deleted entries and drafts always, private unless asked` (use `DraftEntries.start` for the draft, `isDeleted` for the tombstone, `privacyLevel: 1` for private).
  - `rangeFor thisMonth/thisYear/all`: `all` uses `earliest` (or `now` when null) to `now`.
- [ ] **Step 2: Run** `flutter test test/pdf_options_test.dart`. Expected: FAIL.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run.** Expected: PASS.
- [ ] **Step 5: Commit** `feat: pdf options and export selection`.

### Task 4: What prints, and the PDF builder

**Files:**
- Create: `lib/services/pdf/entry_print.dart` (pure model), `lib/services/pdf/journal_pdf.dart` (builder), `lib/services/pdf/pdf_images.dart` (photo resize + Nib PNG)
- Test: `test/entry_print_test.dart`, `test/journal_pdf_test.dart`

**Interfaces:**
- Consumes: `parseDelta`, `renderBlocks`, `PdfTextStyles` (Task 2); `PdfOptions` (Task 3); `moodName`/feeling names from `lib/services/moods.dart`; `promptById` from `lib/services/prompt_library.dart`; `NibMascot` painter from `lib/widgets/nib/nib_mascot.dart`.
- Produces:
  - `class EntryPrint { String time; String? kindLabel /* 'Rant' | 'Tea' */; String? metaLine; int? moodScore; String? moodLine; String? promptText; List<String> photoNames; String? otherMediaLine; List<PdfBlock> body; }`
  - `EntryPrint entryPrint(JournalModel e, PdfOptions o, {String Function(DateTime)? formatTime})`
  - `Future<Uint8List> buildJournalPdf(List<JournalModel> entries, PdfOptions o, {required PdfJob job, void Function(int done, int total)? onProgress, bool Function()? isCancelled, PdfPageFormat? format})`. Throws `PdfCancelled` when `isCancelled()` turns true.
  - `Future<Uint8List?> printablePhoto(File f, {int longEdge = 1600})`: JPEG bytes or null if missing/unreadable.
  - `PdfPageFormat pageFormatFor(Locale l)`: Letter for `US`/`CA`, else A4.

- [ ] **Step 1: Write failing `entry_print` tests:**
  - `metaLine joins place, labels and people only when allowed`: entry with address "Westlands, Nairobi", labels [work], people [Amy]; share defaults → `metaLine == null`; all on → `'Westlands, Nairobi · work · Amy'`.
  - `moodLine is score name plus feelings, hidden when mood is off`: score 4, feelings [grateful, calm] → `'Good · grateful, calm'` (use the real names from `moods.dart`).
  - `kindLabel for rant and tea`, null for normal entries.
  - `photos empty when photos option is off`.
  - `otherMediaLine counts videos and voice notes with plurals`: 2 videos, 1 audio → `'2 videos · 1 voice note'`; none → null.
  - `promptText comes from promptById`.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement `entryPrint`.**
- [ ] **Step 4: Write failing builder tests** (`test/journal_pdf_test.dart`; load fonts from assets with `TestWidgetsFlutterBinding.ensureInitialized()` and `rootBundle`):
  - `single share entry builds without a cover`: bytes start `%PDF`; count `/Type /Page` objects == 1 for a short entry.
  - `export adds a cover page`: two short entries on two days → 2 pages (cover + content).
  - `missing photo files are skipped`: entry lists `MA_IMG_missing.jpg` that doesn't exist → builds, no throw.
  - `accented and emoji text builds`: body "Café 😊 naïve" builds without throwing and without the pdf package's "Unable to find a font to draw" warning (capture `debugPrint`).
  - `cancel stops the build`: `isCancelled` returns true after first progress call → throws `PdfCancelled`.
  - `printablePhoto shrinks to the long edge`: 4000×3000 generated JPEG → decoded result long edge 1600.
- [ ] **Step 5: Run.** Expected: FAIL.
- [ ] **Step 6: Implement `pdf_images.dart`.** `printablePhoto`: decode with `ui.instantiateImageCodec(bytes, targetWidth/targetHeight)` keeping aspect, then `img.encodeJpg(quality: 82)` in `compute`. Nib face: render the `NibMascot` painter for a score into a `ui.PictureRecorder` at 96 px, PNG bytes, cached per score.
- [ ] **Step 7: Implement `buildJournalPdf`.** `pw.MultiPage` with 2 cm margins, footer "N of M"; theme Inter + `fontFallback: [NotoEmoji]`, code JetBrains Mono; date heading (`EEEE, d MMMM y`) when the day changes, wrapped with the first entry's top in a non-splitting container so a heading never ends a page; photos one full width or two per row in `pw.Row`s that don't split; cover for `PdfJob.export` with "Chirp Journal", range, "N entries". Process photos one entry at a time and call `onProgress` per entry so memory stays flat.
- [ ] **Step 8: Run all PDF tests.** Expected: PASS.
- [ ] **Step 9: Commit** `feat: build journal pdfs`.

### Task 5: PDF sheet, preview and entry points

**Files:**
- Create: `lib/widgets/pdf/pdf_options_sheet.dart`, `lib/widgets/pdf/pdf_preview_screen.dart`
- Modify: `lib/screens/journal/journal.dart` (Share dialog, ~line 968), `lib/screens/settings/import_export.dart` (restore "Export as PDF")
- Test: `test/pdf_options_sheet_test.dart`

**Interfaces:**
- Consumes: Tasks 3–4.
- Produces: `Future<void> sharePdfForEntry(JournalModel e)`, `Future<void> showExportPdfSheet()`.

- [ ] **Step 1: Write failing widget tests:**
  - `share sheet starts with place, people and labels unticked` (fresh GetStorage).
  - `share sheet remembers the last choice`: tick "Place", press "Share" (builder stubbed), reopen → ticked.
  - `export sheet shows range choices and disables Create PDF when the range is empty`: no entries this month → button disabled and text "No entries in this range".
  - `export count follows Include private entries`: count line updates when "Include private entries" is ticked (one private entry this month: "1 entry" → "2 entries").
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement the sheet** (one widget, `job` parameter; export adds the range dropdown "This month · This year · All · Choose dates…" using `showDateRangePicker`, and a live entry count). Build the PDF behind a progress dialog ("Building PDF… 120 of 800 entries", Cancel for exports), then push the preview.
- [ ] **Step 4: Implement the preview screen** with `printing`'s `PdfPreview` (`allowSharing: true`, `allowPrinting: true`, `canChangePageFormat: false`, file name `chirp-2026-12-10.pdf` or `chirp-2026-01-01-to-2026-12-31.pdf`).
- [ ] **Step 5: Wire entry points**: "Share as PDF" as the third item in the editor's Share dialog (works for private entries); "Export as PDF" in Import & export opens `showExportPdfSheet()`.
- [ ] **Step 6: Run** the new tests plus `test/journal_editor_test.dart`. Expected: PASS.
- [ ] **Step 7: Emulator check**: share one entry with two photos, export "All"; open both in the preview, print preview shows A4 with page numbers.
- [ ] **Step 8: Commit** `feat: share entries and export the journal as pdf`.

### Task 6: Places service and Location settings

**Files:**
- Create: `lib/services/places.dart`, `lib/screens/settings/location_settings.dart`
- Modify: `lib/screens/settings/settings.dart` (new `CustomListTile` "Location", `selectedPageValue: 'location'`, icon `Icons.place_outlined`)
- Test: `test/places_test.dart`, `test/location_settings_test.dart`, `test/fixtures/` (generated in tests, not committed binaries)

**Interfaces:**
- Produces:
  - `class PlaceFix { final double lat, lon; }`
  - `abstract class LocationSource { Future<LocationAccess> access(); Future<LocationAccess> request(); Future<PlaceFix?> currentFix({Duration timeout}); Future<Placemark?> placemark(double lat, double lon); }` with `enum LocationAccess { granted, denied, deniedForever, serviceOff }`; `DeviceLocationSource` implements it with `geolocator` (`getLastKnownPosition` then `getCurrentPosition`, 8 s timeout) and `geocoding`.
  - `class Places { static Places instance; Places(this.source); LocationSource source; Future<String?> nameFor(double lat, double lon); }`. `nameFor` returns null when `appData.value.lookUpPlaceNames` is false or lookup fails.
  - `String? formatPlaceName(Placemark p)`: first non-empty of `subLocality`/`name` (skipping a `name` that is just a street number or equals `street`), then `locality` (fallback `subAdministrativeArea`, then `administrativeArea`), joined ", ", duplicates removed.
  - `PlaceFix? photoGps(Uint8List jpegBytes)`: EXIF GPS via `img.decodeJpgExif`, with S/W sign; null without GPS, with 0/0, or on any parse error.

- [ ] **Step 1: Write failing tests** (`test/places_test.dart`):
  - `formatPlaceName prefers sub-locality then locality`: `{subLocality: Westlands, locality: Nairobi}` → `'Westlands, Nairobi'`.
  - `formatPlaceName skips house numbers and duplicates`: `{name: '12', street: 'Main St', locality: 'Leeds'}` → `'Leeds'`; `{subLocality: Leeds, locality: Leeds}` → `'Leeds'`.
  - `photoGps reads north-east and south-west`: build JPEGs with `img.encodeJpg` + `ExifData` GPS for 51.5074 N 0.1278 W and 33.8688 S 151.2093 E → signs and values within 1e-4.
  - `photoGps returns null without GPS, for 0,0 and for non-JPEG bytes`.
  - `nameFor returns null when lookups are off` (fake source records zero `placemark` calls).
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement `places.dart`.** Register `Places(DeviceLocationSource())` as `Places.instance` in `main()` next to the other services.
- [ ] **Step 4: Write failing widget tests** (`test/location_settings_test.dart`, fake `LocationSource`):
  - `turning on Save places asks for permission and stays on when granted`.
  - `refused permission flips the switch back and shows how to allow it` (text contains "Settings").
  - `switch shows off when permission was revoked since`: `saveLocation` true in AppData, source `access()` → denied; screen shows the switch off and sets `saveLocation` false.
  - `Look up place names subtitle mentions the phone's map service`.
- [ ] **Step 5: Implement the Location screen** using the Appearance `_save` pattern (`AppDataController().updateTheme(newData: data)`); "Find places from your photos" is a disabled placeholder tile until Task 8.
- [ ] **Step 6: Risk check on the emulator.** Add a photo (gallery and camera) with emulator location set, `adb pull` the stored file, run `photoGps` on it in a scratch test. Record the result (gallery keeps GPS: yes/no) in the commit body. If no and `ACCESS_MEDIA_LOCATION` plus `MediaStore.setRequireOriginal` would fix it, raise it as a follow-up; don't build it here.
- [ ] **Step 7: Run tests.** Expected: PASS.
- [ ] **Step 8: Commit** `feat: places service and location settings`.

### Task 7: Places on new entries and from added photos

**Files:**
- Modify: `lib/services/places.dart`, `lib/widgets/new_entry_sheet.dart` (`startEntry`, all three kinds), `lib/services/app_actions.dart` (`startEntryFromPrompt`), `lib/screens/journal/journal.dart` (~line 409, after images are appended), callers of `attachMedia` in `lib/services/entry_media.dart`
- Test: `test/places_stamp_test.dart`

**Interfaces:**
- Consumes: Task 6.
- Produces:
  - `Future<void> Places.stampNew(String entryId)`: no-op unless `saveLocation`; gets a fix, then re-looks-up with `findEntry(entryId)` and writes only if it's still there, not deleted, and still has no coordinates; saves via `saveEntriesToLocalStorage`.
  - `Future<void> Places.fillFromPhotos(JournalModel entry, List<String> newImageNames)`: no-op unless `saveLocation` and the entry has no coordinates; first photo with GPS wins; saves.

- [ ] **Step 1: Write failing tests** (fake source, Hive temp box as in `test/draft_entries_test.dart`):
  - `stampNew sets coordinates and name when Save places is on`.
  - `stampNew does nothing when Save places is off` (fake `currentFix` never called).
  - `stampNew skips names when lookups are off` (coords set, `address` null).
  - `stampNew never overwrites a place set meanwhile`.
  - `a late fix does not resurrect a discarded entry` (Review Focus 2): delete the entry before the fake fix completes → `findEntry` null, box unchanged.
  - `a stamped rant draft keeps the place in DraftEntries, not Hive`.
  - `an auto-placed empty new entry is still discarded on close` (Review Focus 1): find the empty-entry check added in 4e4784e (`grep -rn "isEmpty\|_isBlank" lib/screens/journal`), stamp a place, run the close path → entry gone.
  - `fillFromPhotos takes the first photo with GPS and never overwrites`.
  - `fillFromPhotos ignores missing files` (Review Focus 3).
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement both methods.** Read photos from `AppFunctions().getDirectory()` the same way the editor resolves image names.
- [ ] **Step 4: Hook them up.** `unawaited(Places.instance.stampNew(id))` right after each new entry is created in `startEntry` (entry, rant, tea) and `startEntryFromPrompt`. `fillFromPhotos` after images are appended at `journal.dart` and after `attachMedia(..., Filetype.image ...)` call sites. If the editor holds a different `JournalModel` instance than the box, refresh the editor's `entry.value` from `findEntry` after stamping so its next save keeps the place.
- [ ] **Step 5: Run** the new tests plus `test/rant_flow_test.dart`, `test/start_from_prompt_test.dart`, `test/journal_editor_test.dart`. Expected: PASS.
- [ ] **Step 6: Commit** `feat: save places on new entries and from photos`.

### Task 8: Find places from your photos

**Files:**
- Modify: `lib/services/places.dart`, `lib/screens/settings/location_settings.dart`
- Test: `test/places_backfill_test.dart`

**Interfaces:**
- Produces: `class BackfillResult { int checked, found, named; }` and `Future<BackfillResult> Places.findPlacesFromPhotos({void Function(int done, int total)? onProgress, Duration lookupGap = const Duration(milliseconds: 1100)})`. Works regardless of `saveLocation`. Also `Future<void> runPhotoBackfillWithUi()` (progress dialog + result snackbar) used by Settings and the map (Task 9).

- [ ] **Step 1: Write failing tests:**
  - `fills coordinates from the first photo with GPS`.
  - `never overwrites existing coordinates or a typed address`.
  - `includes private entries, skips drafts and deleted entries`.
  - `fills a missing address for entries that already have coordinates when lookups are on`; none when off.
  - `bumps updatedAt on every changed entry and leaves others untouched`.
  - `a failed lookup keeps the coordinates`.
  - `unreadable photo files are skipped` (Review Focus 3).
  - `result counts`: 5 entries with photos, 2 with GPS → `checked 5, found 2`.
  (Pass `lookupGap: Duration.zero` in tests.)
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement**, saving each changed entry with the single-entry save.
- [ ] **Step 4: UI.** Enable the Settings tile. Result text: "Found places for {found} of {checked} entries." When `found < checked`, add " Photos picked from the gallery often have their location removed." Nothing to check: "No entries with photos are missing a place."
- [ ] **Step 5: Run.** Expected: PASS.
- [ ] **Step 6: Commit** `feat: find places for old entries from their photos`.

### Task 9: The Map screen

**Files:**
- Create: `lib/screens/map/map_screen.dart`, `lib/screens/map/map_data.dart`, `lib/screens/map/stack_sheet.dart`
- Delete: `lib/screens/map/map.dart` (the "Coming Soon" `MapWidget`); update its imports
- Modify: `lib/services/routes.dart` (`RouteClass.map` → `MapScreen`, behind `AuthMiddleware`), `lib/widgets/drawers_widget.dart` ("Map" tile after "Places", `Icons.map_outlined`)
- Test: `test/map_data_test.dart`, `test/map_screen_test.dart`

**Interfaces:**
- Consumes: `openEntry(id)`; `runPhotoBackfillWithUi()` (Task 8); the Location settings enable flow (Task 6, expose `Future<bool> enableSavePlaces()` from `places.dart` if not already).
- Produces:
  - `List<JournalModel> mappableEntries(Iterable<JournalModel> all)`: live, `privacyLevel == 0`, not draft, both coordinates non-null and in range, not (0,0).
  - `Map<String, dynamic> entriesGeoJson(List<JournalModel> e)`: FeatureCollection, `properties: {id, t: timestamp ms}`.
  - `List<String> stackOrder(List<JournalModel> e)`: ids newest first.
  - `List<String> idsNear(Map<String, Point<double>> screenPoints, Point<double> tap, double radiusPx)`: fallback for stack membership.
  - `const lightStyle = 'https://tiles.openfreemap.org/styles/positron'`, `darkStyle = 'https://tiles.openfreemap.org/styles/dark'`. Verify both with `curl -sI` (200) before using; if `dark` doesn't exist, pick the darkest style OpenFreeMap lists.

- [ ] **Step 1: Write failing `map_data` tests**: `mappableEntries` excludes private, drafts, deleted, null/half coordinates, (0,0), out-of-range; GeoJSON coordinates are `[lon, lat]`; `stackOrder` newest first; `idsNear` includes on-radius points and excludes beyond.
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement `map_data.dart`.** Run tests: PASS.
- [ ] **Step 4: Write failing widget tests** (`map_screen_test.dart`; the screen takes an optional `mapBuilder` so tests don't create a platform view):
  - `empty state when no entry has a place` shows Nib, "Turn on Save places" and "Find places from your photos".
  - `"Turn on Save places" hides when it's already on`.
  - `the app bar menu offers "Find places from your photos"` (also when the map has pins).
  - `drawer has a Map item that opens /map`.
  - `stack sheet lists entries newest first and opens the tapped one` (pump `StackSheet` directly; `openEntry` faked).
- [ ] **Step 5: Implement `MapScreen`.** `MapLibreMap` with the theme's style; on style loaded, `addSource('entries', GeojsonSourceProperties(data: entriesGeoJson(...), cluster: true, clusterRadius: 50, clusterMaxZoom: 16))`; layers: cluster circles (filter `['has','point_count']`, colour = theme accent hex, radius stepped by count 18/22/28), count text (`['get','point_count_abbreviated']`, a font the style ships, e.g. "Noto Sans Regular", white or on-accent colour), single pins (circle radius 7, accent, 2 px white stroke). Re-set source data when `journalEntriesList` changes. Taps via `onFeatureTapped`/`queryRenderedFeatures`: single → `openEntry(id)`; cluster → leaves through the plugin's cluster-leaves API if the pinned version has one, else `idsNear` with `toScreenLocationBatch`, then `StackSheet`. `myLocationEnabled` only when permission is granted. Opening camera: user at zoom 11; else `fitBounds` over all pins (padding 48); else zoom 1. Attribution visible. A quiet banner "The map needs a connection" when offline (use the app's existing connectivity check if any, else skip).
- [ ] **Step 6: Run** the widget and data tests. Expected: PASS.
- [ ] **Step 7: Emulator check**: 6 entries at 3 spots in one city plus 1 abroad → stacks with counts at low zoom, split on zoom-in; tap single and stack; dark theme; deny permission → fits pins.
- [ ] **Step 8: Commit** `feat: map of entries with grouped pins`.

### Task 10: Editing an entry's place

**Files:**
- Create: `lib/widgets/place_sheet.dart`, `lib/screens/map/pick_place_screen.dart`
- Modify: `lib/screens/journal/journal.dart` (tap on the header place text ~line 624–640; "Place" in the editor menu; when the entry has no place the menu item still shows)
- Test: `test/place_sheet_test.dart`

**Interfaces:**
- Consumes: `Places` (Tasks 6–7), map styles (Task 9).
- Produces: `Future<void> showPlaceSheet(JournalModel entry)` and `Future<PlaceFix?> pickPlaceOnMap({PlaceFix? start})`.

- [ ] **Step 1: Write failing tests** (fake source):
  - `editing the name changes only address` (coords unchanged, `updatedAt` bumped).
  - `Use where I am now sets coordinates and looks up the name` (lookups on), asks for permission when not granted, shows a note on refusal.
  - `Remove place clears latitude, longitude and address`.
  - `Choose on map result sets coordinates` (inject a fake `pickPlaceOnMap`).
- [ ] **Step 2: Run.** Expected: FAIL.
- [ ] **Step 3: Implement the sheet** and the picker screen (MapLibre, centre crosshair overlay, "Done" returns the camera target; starts at the entry's place, else the user, else zoom 1).
- [ ] **Step 4: Wire into the editor.** Saving goes through the editor's own `entry.value` + `saveEntriesToLocalStorage`.
- [ ] **Step 5: Run** the new tests plus `test/journal_editor_test.dart`. Expected: PASS.
- [ ] **Step 6: Emulator check**: change, type, pick on map, remove; the Home row's address follows.
- [ ] **Step 7: Commit** `feat: change or remove an entry's place`.

### Task 11: Docs and final checks

**Files:**
- Modify: `docs/ROADMAP.md` (mark 3.5 and 3.6 done, tested on Pixel_8 emulator, like 3.1–3.4, with spec path and key files), `CLAUDE.md` (key files rows: `lib/services/pdf/`, `lib/widgets/pdf/`, `lib/services/places.dart`, `lib/screens/map/`, `lib/screens/settings/location_settings.dart`; navigation flow gains `drawer → /map`)

- [ ] **Step 1: Update both docs.**
- [ ] **Step 2: Run** `flutter analyze` (no new issues) and `flutter test` on the host (all PASS).
- [ ] **Step 3: Run** `graphify update .`.
- [ ] **Step 4: Commit** `docs: record pdf export and the map (phase 3.5, 3.6)`.
