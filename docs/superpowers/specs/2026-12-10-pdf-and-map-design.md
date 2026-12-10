# PDF export and the Map (Phase 3.5 and 3.6)

Date: 2026-12-10. Status: approved design, ready for a plan.

## Why

- **PDF**: the writer wants to share entries with friends and to keep a printed copy of their journal. Both come from one PDF layout.
- **Map**: entries should show where they were written. Today almost nothing has a place, because the editor never saves one. So the map needs places to come in first: from where the phone is when an entry starts, and from the location in photos.

## Goals

1. Share one entry as a PDF from the editor.
2. Export a date range, or the whole journal, as one printable PDF.
3. Before either, a small sheet lets the writer choose what goes in (photos, mood, place, people, labels).
4. Save a place on new entries, behind a setting that is off until the writer turns it on.
5. Fill a missing place from a photo's location, both when a photo is added and once for old entries ("Find places from your photos").
6. Let the writer change or remove an entry's place.
7. A full-screen Map from the drawer: one pin per entry, nearby pins grouped into numbered stacks.

## Non-goals

- Printing mood background doodles. On paper they waste ink and get in the way of the text.
- Video or voice notes inside the PDF (they're listed, not embedded).
- Offline map downloads.
- Location for videos (no EXIF to read).
- Routes, heatmaps, or a timeline on the map.

## Anti-goals (a failure even if it works)

- A shared PDF that shows a friend more than the writer meant to share: place, people or labels left in by default, or private entries leaking into an export.
- Overwriting a place the writer set by hand.
- Saving location without the writer turning it on, or asking for location permission before they choose to.
- A map that needs an API key or an account, or a tile host whose terms forbid app use.
- A PDF that only looks right on screen: grey-on-grey colours, no margins, no page numbers.

## Constraints

- Android and iOS only. Test on the Pixel_8 emulator (set the location with `adb emu geo fix <lon> <lat>`).
- `pdf: ^3.11.0` and `printing: ^5.12.0` are already dependencies. `lib/services/pdf_create.dart` is the package's résumé demo with sample personal details. Nothing calls it, so it gets deleted, along with the dead `exportPDF` branch in `AppFunctions.exportJournal`.
- Entry text is a Quill Delta JSON string (`JournalModel.json`). Media is stored as filename lists (`images`, `videos`, `audio`) resolved through `AppFunctions().getDirectory()`. The editor has no inline image embeds.
- `JournalModel` already has `latitude` (HiveField 6), `longitude` (7) and `address` (8), and they sync through `toJson`. **No new entry fields.**
- Anything that changes an entry outside `JournalEntriesController` must bump `updatedAt`, or sync won't send it. That covers photo fill and backfill.
- Use `findEntry(id)` for lookups. Drafts (rants not yet kept) are never exported and never shown on the map. Private entries (`privacyLevel != 0`) are hidden from the map and left out of exports unless the writer ticks "Include private entries".
- Read the user with `AccountService.instance.uid`. Nothing here may be Firebase-only.
- AppData HiveFields used so far go up to 25, so the new ones are 26 and 27.

## Approaches

**Map tiles**
- **A. MapLibre (`maplibre_gl`) with OpenFreeMap vector tiles.** Picked. Free, no key or account, no request limits, app use allowed, OpenStreetMap data. It draws on the device, stays sharp at any zoom, and has built-in clustering. Cost: a few MB more in the app; cluster markers are map layers (circles and text), not Flutter widgets.
- B. `flutter_map` with raster tiles. Pure Flutter with widget markers, but providers that allow app use need an account and key (Stadia, MapTiler), and OpenStreetMap's own servers ask apps not to rely on them. Rejected: a key to manage in an open-source repo, or a terms risk.

**Place names**
- **1. The phone's geocoder (`geocoding` package).** Picked. Free and fast. On Android it asks Google, so it sits behind a switch, "Look up place names" (on by default). Off means coordinates only, plus any name the writer types.
- 2. Nominatim. One request a second, no bulk use. Rejected: it rules out the backfill.
- 3. No lookup at all. Rejected as the default: lists and the map lose the "where" at a glance. It remains available as the switch's off state.

**PDF**: one sensible way. Use the `pdf` package with our own Delta-to-PDF converter. No package converts Quill to PDF without a web view.

## Design: PDF

### One layout, two jobs

A shared entry is a one-entry export, so there's one look to maintain.

- **Page**: A4 with print margins (about 2 cm). Letter for `en_US` and `en_CA` locales (builder's call on detection). Footer: page number "3 of 41". Black text on white. The accent colour is used sparingly for date headings and must still read in greyscale.
- **Cover page** (multi-entry exports only): "Chirp Journal", the date range ("1 January – 31 December 2026"), and the number of entries.
- **Order**: oldest first, like a book. When the day changes, a large date heading ("Tuesday, 9 December 2026") starts the day. No forced page break per day (saves paper), but a day heading never sits alone at the bottom of a page.
- **Each entry**:
  1. Time, plus "Rant" or "Tea" as a small label for those kinds.
  2. A meta line, only for what the options allow: place, labels, people.
  3. Mood, if allowed and set: Nib's face for the score (render `NibMascot`'s painter to a PNG, untinted or lightly tinted), the score name and the feelings as words ("Good · grateful, calm").
  4. The prompt text in italics, if the entry came from one (`promptById`).
  5. The body.
  6. Photos, if allowed. One photo goes full width; more go two per row. Each is scaled to about 1600 px on its long edge and re-encoded as JPEG so a large export stays a sensible size. Rows never split across a page.
  7. A quiet line for media the PDF can't hold: "2 videos · 1 voice note".
- **Delta to PDF** (`lib/services/pdf/delta_to_pdf.dart`, pure Dart, unit-tested): paragraphs; bold, italic, underline and strikethrough; headings 1 to 3; bullet and numbered lists with nesting; checklists (drawn box, ticked or not); quotes (left bar); code blocks (monospace); links (clickable, shown as text). Anything unknown falls back to plain text and must never throw.
- **Fonts**: bundle the text font's TTFs (regular, bold, italic) as assets so text prints offline. Emoji need a fallback font or they print as boxes. Builder's call on how: bundle a monochrome Noto Emoji, or fetch one through `PdfGoogleFonts` with a cached fallback. Text must never depend on the network.

### Options sheet

Shown before every PDF. The same widget serves both jobs.

```
Share as PDF                    Export as PDF
 [x] Photos                      Range: [This month ▾]  (This month · This year · All · Choose dates…)
 [x] Mood and feelings           [x] Photos
 [ ] Place                       [x] Mood and feelings
 [ ] People                      [x] Place
 [ ] Labels                      [x] People
        [Share]                  [x] Labels
                                 [ ] Include private entries
                                         [Create PDF]
```

- Defaults: Share has place, people and labels **off**. Export has everything on except private entries.
- The choices are remembered per job, on this device only (GetStorage keys `pdfShareOptions` and `pdfExportOptions`). They don't sync.
- Export with no entries in range: say so in the sheet and disable the button.

### Where it lives

- **Editor**: the existing Share dialog (`journal.dart`, "Share entry") gets a third item, "Share as PDF". It works on private entries too, because sharing one is the writer's explicit choice.
- **Settings › Import & export**: the commented-out "Export as PDF" item comes back and opens the export sheet.
- Both build the PDF with progress ("Building PDF… 120 of 800 entries", cancellable for exports), then open a preview screen (`printing`'s `PdfPreview`) with **Share** and **Print**. Image decoding and resizing runs off the UI thread. Builder's call on how to keep memory flat on very large exports.
- Code: `lib/services/pdf/` (builder, converter, options model) and `lib/widgets/pdf/` (options sheet, preview screen).

## Design: places

### Settings

A new **Location** section in Settings:

- **Save places** (`AppData.saveLocation`, HiveField 26, default off). Turning it on asks for location permission (when in use). If refused, the switch goes back off with a short note on how to allow it in system settings.
- **Look up place names** (`AppData.lookUpPlaceNames`, HiveField 27, default on). The subtitle says that names come from the phone's map service. Off means coordinates only.
- **Find places from your photos** (button, see below).

### New entries

When Save places is on and a new entry, rant or tea starts (`startEntry`, prompt starts, the daily-reminder start), take the last known position at once, or the current one if there is none (a few seconds' timeout), without blocking the editor. Save `latitude` and `longitude`; if lookups are on, fill `address` with a short name. Builder's call on the format: aim for "Westlands, Nairobi", meaning sub-locality or name, then locality. Re-opened entries and imported entries never get a place this way. A rant's place lives in the draft and goes with it if it's let go.

### Photos fill a missing place

When Save places is on and a photo is added to an entry with no coordinates, read the GPS from the stored file's EXIF (the `exif` package, pure Dart). If found, set the coordinates and look up the name if allowed. An existing place is never changed.

### Find places from your photos

A one-time sweep, offered on the map's empty state, in the map's menu and in Settings › Location. It works whether or not Save places is on, because pressing it is the writer's explicit choice.

- It goes through every live entry (private included: they get a place but stay off the map) that has photos and no coordinates, and takes the first photo with GPS.
- When lookups are on, it also fills a missing `address` for entries that already have coordinates.
- Name lookups are spaced out, since iOS throttles them. If a lookup fails, the entry keeps its coordinates without a name.
- It bumps `updatedAt` on every entry it changes and saves through the controller, so sync sends them.
- It shows progress, then "Found places for 37 of 120 entries". It never overwrites a place.

### Editing a place

Tapping the place in the editor's header row, or "Place" in the editor menu, opens a sheet:

- the current name (editable text, which changes only `address`)
- **Use where I am now** (asks for permission if needed)
- **Choose on map**: a full-screen map with a centre crosshair and Done; the name is looked up if allowed
- **Remove place** (clears all three fields)

Every change bumps `updatedAt`.

## Design: the Map

- Route `/map` (authenticated), drawer item **Map** next to Places. Code in `lib/screens/map/`, replacing the "Coming Soon" `MapWidget`.
- `maplibre_gl` with an OpenFreeMap style: a light style for light theme, a dark style for dark theme (builder picks the closest OpenFreeMap styles). Show the required attribution (OpenFreeMap, OpenMapTiles, © OpenStreetMap contributors).
- **Pins**: a GeoJSON source of live, non-private, non-draft entries with coordinates, `cluster: true`. Single entries are a pin or dot in the theme's accent colour with no number. Stacks are accent circles with the count, sized by count. Zooming in splits them. The source updates when `journalEntriesList` changes.
- **Taps**: a single pin calls `openEntry(id)`. A stack opens a bottom sheet listing its entries (via cluster leaves), newest first, in the same row style as Home lists. Tapping a row opens that entry.
- **Opening view**: with location permission, show the blue dot and centre on the writer at about city zoom. Without it, fit all pins on screen. With neither, show a world view.
- **Empty state** (no visible entries with a place): Nib, one line explaining places, a **Turn on Save places** button (asks for permission and flips the setting) and a **Find places from your photos** button.
- Offline: MapLibre's own cache shows what was seen before. A quiet note says the map needs a connection.

## Platform changes

- Android: `ACCESS_COARSE_LOCATION` and `ACCESS_FINE_LOCATION`. Builder checks the MapLibre min SDK against the app's.
- iOS: `NSLocationWhenInUseUsageDescription` ("Chirp saves where you write when you turn on Save places.").
- New packages: `maplibre_gl`, `geolocator`, `geocoding`, `exif`, plus whatever the emoji fallback needs. All are open-source and GPL-compatible. Builder confirms the licences.

## Testing

- Unit: the Delta-to-PDF converter for each block and inline type and unknown input; export selection (range, private on and off, drafts and deleted entries never); options defaults and persistence; EXIF GPS read from fixture JPEGs (with and without GPS, southern and western signs); backfill never overwrites and bumps `updatedAt`; place formatting; cluster sheet ordering.
- Pixel_8 emulator by hand: share an entry and an export with photos, open in a PDF viewer and print preview; turn on Save places, start entries at two emulator locations; add a camera photo; run the backfill; map with stacks, taps, the empty state, dark theme.

## Risks

- **Picked photos may carry no location.** Android's photo picker removes GPS, and `image_picker`'s `imageQuality: 90` re-encode may drop it too. Check this first on the emulator. If picked photos have no GPS, photo fill and backfill will mostly find camera photos and imported files. That's acceptable and was already said to the writer, but say it in the result message ("Found places for 3 of 120. Photos picked from the gallery often have their location removed."). Builder's call on whether `ACCESS_MEDIA_LOCATION` plus the original-file route recovers some.
- A very large export with thousands of photos can be slow and heavy. Progress, cancel and off-thread resizing cover most of it.

## Calls made in this design (not asked)

- No forced page break per day; oldest first; A4 (Letter in US and Canada).
- Prompt text printed above the body; videos and voice notes listed, not embedded.
- PDF option choices are remembered per device, not synced.
- Photo fill on add needs Save places on; the backfill button works regardless.
- The backfill gives private entries places too (they stay off the map).
- Preview screen with Share and Print, rather than going straight to the share sheet.
- Location settings live in a new Settings › Location section.
