# Contributing to Chirp Journal

Thanks for helping. Bug reports, fixes, translations and features are all
welcome. For anything bigger than a small fix, open an issue first so we can
agree on the approach before you spend time on it.

## Set up

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install)
(stable channel; CI uses the version in `.github/workflows/ci.yml`) and
Android Studio or Xcode for a device.

The app uses Firebase for Chirp accounts, so it needs a Firebase project of
your own:

1. Create a project in the [Firebase console](https://console.firebase.google.com)
   and turn on Authentication (email/password and Google), Firestore and
   Storage.
2. Run `flutterfire configure` in the repository. It writes
   `android/app/google-services.json` and
   `ios/Runner/GoogleService-Info.plist` (both git-ignored) and overwrites
   `lib/config/firebase_options.dart` for your project. Don't commit your
   version of that file: `git update-index --skip-worktree
   lib/config/firebase_options.dart` keeps it out of your commits.
3. Deploy the rules: `firebase deploy --only firestore:rules,storage`.

Then:

```sh
git submodule update --init   # llama.cpp, for the AI
flutter pub get
flutter run
```

For an iPhone, run `scripts/build_ios_ai.sh` first, and again after changing
anything in `native/`. It needs CMake and Ninja.

Google Drive sync also needs the Drive API turned on in the same Google
Cloud project. Syncing with your own server needs no Google services at all:
run [chirp-journal-server](https://github.com/NOVACOAX/chirp-journal-server)
locally (see "Tests" below).

## Find your way around

[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the app is put
together: accounts, storage, sync and encryption. Planned work is in
[docs/ROADMAP.md](docs/ROADMAP.md).

## Tests

```sh
flutter analyze
flutter test
```

Some tests sync with a real server. They're skipped unless
`CHIRP_TEST_SERVER` points at an empty one in multi-user mode:

```sh
# in a checkout of chirp-journal-server
CHIRP_DATA_DIR=$(mktemp -d) CHIRP_MODE=multi CHIRP_PORT=18080 dart run bin/server.dart &

# here
CHIRP_TEST_SERVER=http://localhost:18080 flutter test
```

`integration_test/device_test.dart` runs the same tests on a phone, where
crypto and storage use native code. It **uninstalls the debug app when it
finishes**, so don't run it on a phone whose debug app holds data you want.

Please add or update tests with your change. Anything touching sync or
encryption needs tests.

## Conventions

- **Commits** follow [Conventional Commits](https://www.conventionalcommits.org):
  `feat:`, `fix:`, `perf:`, `docs:`, `chore:` and so on. Mark changes that
  older versions can't read (data or backup formats) with `!`.
- **Formatting:** run `dart format` on the files you change, and only those.
- **Hive models** (`lib/models/`): never reuse a `@HiveField` number. After
  changing an annotation, run
  `dart run build_runner build --delete-conflicting-outputs`. Never edit
  `.g.dart` files by hand; CI checks they're up to date.
- **Entries changed outside `JournalEntriesController`** must bump
  `updatedAt`, or sync won't send them.
- **Accounts:** read the signed-in user from `AccountService`, not
  `FirebaseAuth`, so accounts on a user's own server work too.
- **Firebase rules:** users may only read and write their own `users/{uid}`
  doc. Never query `users` across accounts.
- **Words in the app:** short, plain and specific. Say what happened and
  what to do next.

## Pull requests

1. Fork the repository and branch from `main`.
2. Make the change, with tests.
3. Make sure `flutter analyze` and `flutter test` pass.
4. Open a pull request that says what changes for the person using the app,
   and how you tested it (which phone, if any).

## Licensing

By contributing you agree that your contribution is licensed under the
project's license, GPL-3.0-or-later with the app-store permission. Nib
(`mascot/` and `lib/widgets/nib/`) and the welcome-screen images are under
CC BY-NC-SA 4.0 instead (see [NOTICE.md](NOTICE.md)). Because that license
blocks commercial use, changes to them need a separate agreement with the
maintainers, so please open an issue before working on them. Please don't
send changes to the names, logos or app icon, or add images you don't have
the rights to.

## Security

Please don't report security problems in public issues. See
[SECURITY.md](SECURITY.md).

## Conduct

Everyone taking part follows the [code of conduct](CODE_OF_CONDUCT.md).
