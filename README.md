# Chirp Journal

A feature-rich, cross-platform journaling app built with Flutter. Chirp Journal lets you capture daily thoughts, memories, and media in a beautiful, secure, and adaptive interface — with cloud backup and offline-first local storage.

**Version**: 2.2.0+6 · **Platform**: Android, iOS

---

## Features

- **Rich text editor** — Format entries with bold, italic, headings, lists, links, and more via `flutter_quill`
- **Media attachments** — Embed images, videos, and audio recordings directly in entries
- **Calendar view** — Browse and navigate entries by date
- **Media gallery** — Visual grid of all photos and videos across your journal
- **Google Drive backup & restore** — Back up your entire journal to your Google account and restore on any device
- **Biometric lock** — Protect your journal with Face ID / fingerprint via `local_auth`
- **Google Sign-In & Email/Password auth** — Secure Firebase authentication
- **export/import** — Export/import entries from other apps.
- **Themes** — System, light or dark, using your phone's wallpaper colors or a color you pick
- **Search** — Full-text search with highlighted matches, filters for photos, videos, voice notes, tags and places
- **On This Day & pinned entries** — Past entries from today's date and up to 5 pinned entries at the top of Home
- **Reminders** — Daily reminder, On This Day and streak notifications, each with its own switch
- **Home-screen shortcuts** — Start a new entry, photo, video or voice note from the app icon
- **Adaptive layout** — Responsive two-pane design for tablets (≥600 px wide), single-pane for phones
- **Offline-first** — All journal data stored locally in Hive; no internet required to read or write
<!-- - **Push notifications** — Firebase Cloud Messaging for reminders and updates -->
<!-- - **Map integration** — View entries with location context on a Google Map -->

---

## Tech Stack

| Layer | Technology |
|---|---|
| Framework | Flutter / Dart |
| State & DI | GetX (`get`) |
| Local storage | Hive + `hive_flutter` |
| Auth | Firebase Authentication + Google Sign-In |
| Cloud DB | Cloud Firestore (user profiles) |
| Cloud backup | Google Drive API (`googleapis`) |
| Rich text | `flutter_quill` (QuillDelta) |
| Notifications | Firebase Cloud Messaging + `flutter_local_notifications` |
| PDF | `pdf` + `printing` |
| Biometrics | `local_auth` |
| Media | `image_picker`, `video_player`, `audioplayers`, `audio_waveforms` |

---

## Project Structure

```
lib/
├── main.dart                   # Entry point — Firebase/Hive init, biometric lock
├── main_wrapper.dart           # Auth gate routing
├── models/                     # Hive data models (JournalModel, AppData, UserModel)
├── services/
│   ├── auth.dart               # Firebase auth service (europe-west1 region)
│   ├── binding.dart            # GetX AuthBinding — AppDataController, UserController, SyncService
│   ├── controllers.dart        # UserController, JournalEntriesController, AppDataController
│   ├── functions.dart          # AppFunctions utility — file I/O, media, theming, dates
│   ├── routes.dart             # Named routes + AuthMiddleware
│   └── sync/                   # Sync with Google Drive and/or your own server (end-to-end encrypted)
├── screens/
│   ├── auth/                   # Login, register, welcome screens
│   ├── home/                   # Home feed
│   ├── journal/                # Entry editor (Quill)
│   ├── calendar/               # Calendar view
│   ├── media/                  # Photo/video gallery
│   ├── map/                    # Map view
│   └── settings/               # App settings
├── shared/
│   └── variables.dart          # Global reactive singletons + enums
└── widgets/
    └── two_pane_scaffold.dart  # Adaptive tablet layout
```

---

## Getting Started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (Dart SDK is bundled)
- Android SDK / Xcode (for device targets)
- A Firebase project with **Authentication**, **Firestore**, **Storage**, **Messaging**, **Crashlytics**, and **App Check** enabled
- Google Drive API enabled in your Google Cloud project (for backup/restore)

### Setup

```bash
# 1. Clone the repo
git clone https://github.com/novacoax/chirp-journal.git
cd chirp-journal

# 2. Install dependencies
flutter pub get

# 3. Run the app
flutter run
```

### Common development commands

```bash
# Static analysis
flutter analyze

# Run tests
flutter test

# Run a single test file
flutter test test/path/to/test_file.dart

# Regenerate Hive type adapters (required after modifying @HiveType models)
dart run build_runner build --delete-conflicting-outputs

# Regenerate splash screen assets
dart run flutter_native_splash:create

# Regenerate app icons
dart run flutter_launcher_icons
```

---

## Architecture Notes

**Storage strategy**: Journal entries are stored entirely in Hive (`journalBox`, opened per user UID on sign-in). Entry content is a QuillDelta JSON string; media filenames (not full paths) are stored in the model and resolved at runtime via `AppFunctions().getDirectory()`. User profile data lives in Firestore at `users/{uid}`. App settings (theme, backup status, streak) are in `appDataBox`.

**Navigation flow**:
```
MainWrapper
  ├─ unauthenticated → Welcome → Login / Register
  └─ authenticated   → TopLevelWrapper (Home | Media | Calendar)
                           └─ detail pane → Journal (entry editor)
```

**Hive model rules**: Field numbers are permanent — never reuse a `@HiveField` number after removing a field. Always increment to the next available integer for new fields. Never edit `.g.dart` files manually; regenerate them with `build_runner`.

---

## Roadmap

Planned work and decisions are in [docs/ROADMAP.md](docs/ROADMAP.md).

---

## Contributing

Contributions are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) covers setting
up your own Firebase project, running the tests and the conventions;
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the app is built.
Please follow the [code of conduct](CODE_OF_CONDUCT.md), and report security
problems privately as described in [SECURITY.md](SECURITY.md).

---

## Contact

- **Questions and bug reports**: [GitHub Issues](https://github.com/NOVACOAX/chirp-journal/issues)
- **Website**: [chirp.magpiethebrand.com](https://chirp.magpiethebrand.com)
- **GitHub**: [novacoax/chirp-journal](https://github.com/novacoax/chirp-journal)

---

## License

The source code is licensed under the [GNU General Public License v3.0 or later](LICENSE), with an extra permission to distribute through app stores. Nib the magpie (`mascot/` and the code that draws Nib) and the welcome-screen images are licensed under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/), so they can't be used commercially; a fork sold or distributed commercially must remove them. The Chirp Journal, MAgPIE and Nib names, the app icon and the logos are trademarks and aren't licensed, and the Unsplash photos belong to their photographers. See [NOTICE.md](NOTICE.md) for the details.
