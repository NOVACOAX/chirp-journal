# How Chirp Journal is built

A short map of the app for contributors. [CLAUDE.md](../CLAUDE.md) has more
detail on individual files.

## The pieces

```
lib/
  main.dart            start-up: Firebase, Hive, AccountService, splash, lock
  models/              Hive models (JournalModel, AppData, UserModel)
  screens/             UI, one folder per area
  services/
    account.dart       who is signed in, and account moves
    controllers.dart   GetX controllers: user, journal entries, app data
    sync/              sync engine, Drive and server backends, encryption
    routes.dart        named routes and the sign-in guard
  widgets/             shared widgets
```

State, dependency injection and navigation all use
[GetX](https://pub.dev/packages/get).

## Accounts

`AccountService` (`lib/services/account.dart`) holds the signed-in account,
which is one of two kinds:

- **Chirp account:** Firebase Auth, with the profile in Firestore at
  `users/{uid}`.
- **Server account:** an account on the user's own
  [chirp-journal-server](https://github.com/NOVACOAX/chirp-journal-server),
  with no Firebase at all. Its profile is stored on the server, encrypted.

The rest of the app only sees `uid`, which names the journal's storage, so
it doesn't care which kind is signed in. A Chirp account can link a server
with the same email and password; Chirp then stays in charge of the
password, and signing in either way signs in to both.

`UserController` follows the account: on sign-in it opens that account's
journal and shows the home screen; on sign-out it closes it.

## Storage

- **Hive** holds the journal on the phone: one box per account
  (`journalBox`), plus app settings (`appDataBox`). Entry text is Quill
  Delta JSON in `JournalModel.json`. Photos, videos and voice notes are
  files on the phone; entries store only their file names.
- **Secure storage** holds server sessions and keys.
- **Firestore** holds Chirp account profiles and feedback. Journal entries
  never go to Firestore.

## Sync

`SyncEngine` (`lib/services/sync/sync_engine.dart`) merges the phone's
journal with a `SyncBackend`:

- Each entry is a record; the newest `updatedAt` wins.
- Deleted entries become tombstones, so deletions spread to other phones.
  Tombstones are purged once every recently active phone has seen them.
- Media files are matched by MD5 and only uploaded once.

There are two backends, and either or both can be on:

- **Google Drive** (`drive_sync_backend.dart`): one file per entry and per
  media file in the app's hidden Drive folder. Not encrypted beyond what
  Google does.
- **Your own server** (`server_sync_backend.dart`): end-to-end encrypted.

`SyncService` decides when to sync (after changes, when the app opens, every
15 minutes while it's open) and keeps the status the Sync settings show.

## Encryption (server sync)

`journal_crypto.dart` does all of it on the phone:

1. PBKDF2-SHA256 (310,000 iterations) and HKDF turn the password into an
   **auth key**, the only thing sent to the server, and an **unlock key**,
   which never leaves the phone.
2. A random **journal key** is stored on the server wrapped with the unlock
   key, so a password change only re-wraps it.
3. Entries and media are AES-256-GCM. Ids on the server are HMACs, so the
   server can't link them to entries or file contents.

The server's README explains the scheme in more detail, including API keys.
Any change here must keep the test vectors in
`test/journal_crypto_test.dart` passing: the server's web page derives the
same keys.

## Native channels

Some features call the phone's own APIs through small method channels,
with the Dart side in `lib/services/` and the native side in
`android/app/src/main/kotlin/.../` and `ios/Runner/`:

| Channel | Dart | What it does |
|---|---|---|
| `chirp/video` (+ `chirp/video/progress`) | `video_native.dart` | Trims One second a day clips, reads a clip's size, length and loudness, and joins clips into the movie. Media3 Transformer on Android, AVFoundation on iOS. |
| `chirp/dictation` (+ `chirp/dictation/events`) | `dictation.dart` | Speech to text with the on-device recognizer only. No cloud fallback. |
| `chirp/share` (Android) | `share_intake.dart` | Hands text and files shared from other apps to Dart. `ShareReceiverActivity` copies the files first, then brings up `MainActivity`. |

The Android home-screen widget (`CaptureWidgetProvider.kt`) uses the
`home_widget` package; `home_widget_sync.dart` tells it whether today has a
clip, and its buttons open `chirp://action/<shortcut>` links that go through
the same code as the app shortcuts.

## Where to start

- A bug in a screen: find the screen under `lib/screens/`, then follow its
  calls into `services/`.
- Anything about sync: read `sync_engine.dart` and its tests
  (`test/sync_engine_test.dart`) first. The tests use in-memory fakes for
  the backend, the journal and the media folder.
