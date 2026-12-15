<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset=".assets/images/chirp_journal_logo_dark.png">
    <img src=".assets/images/chirp_journal_logo.png" width="140" alt="Chirp Journal logo: a white bird">
  </picture>
</p>

<h1 align="center">Chirp Journal</h1>

<p align="center">
  A private journal for Android and iPhone, with a magpie called Nib.<br>
  Your entries stay on your phone, and sync only where you choose.
</p>

<p align="center">
  <a href="https://chirp.magpiethebrand.com">Website</a> ·
  <a href="https://github.com/NOVACOAX/chirp-journal-server">Run your own server</a> ·
  <a href="docs/ROADMAP.md">Roadmap</a> ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

<p align="center">
  <img src="docs/images/home.webp" width="19%" alt="Home: a pinned entry and the latest days, with photos and moods">
  <img src="docs/images/entry.webp" width="19%" alt="An entry with a photo, a label, a mood and a doodled background">
  <img src="docs/images/nib.webp" width="19%" alt="Talking to Nib about a call with Grandma">
  <img src="docs/images/moods.webp" width="19%" alt="Moods: a month of coloured days and a chart">
  <img src="docs/images/streaks.webp" width="19%" alt="An 11 day streak, with a calendar and badges">
</p>

## What it does

**Write**

- Rich text entries with photos, videos, voice notes, labels, people and places
- **Rant**: get it out, then keep it or let it go. Nothing is saved unless you choose to keep it
- **Tea**: a story about someone, with updates as it unfolds
- A writing prompt each day, and dictation that stays on the phone
- **One second a day**: a short clip each day, joined into a movie

**Look back**

- Moods and feelings, with a calendar, a chart and what goes with your good days
- A calendar, a media gallery, a map and On This Day
- Streaks with freezes, and badges for Nib's nest
- Search by words, dates, mood, people and places

**Keep it private**

- Works offline. Everything is stored on the phone first
- **The vault** encrypts the entries you pick, behind its own PIN
- Lock the whole app with your fingerprint or face
- Sync with Google Drive, your own end-to-end encrypted server, both or neither
- Export everything as a zip or PDF. Import from Chirp Journal or Day One

**Make it yours**

- Light, dark and color themes, home screen widgets, and a two-pane layout on tablets

## Nib and the AI

<img src="mascot/animations/nib-hello.gif" width="130" align="right" alt="Nib the magpie waving">

Nib is a magpie who listens. The AI is off until you turn it on, and it runs
on your phone: you can talk to Nib, search by meaning ("day at the beach"
finds "we swam in the sea") and dictate, and none of it goes to an AI company.

| | Runs on phones with | Download |
|---|---|---|
| Dictation, smart search and finding what's in photos | 4 GB of memory | 150 MB |
| Talking to Nib | 6 GB of memory | 1.2 GB in all |

If your phone can't run them, [your own server](https://github.com/NOVACOAX/chirp-journal-server#ai-for-phones-that-cant-run-it)
can do Nib and smart search instead. Chirp asks first and tells you what the
server will read. Vault entries are never sent, and the server keeps nothing
it's asked.

Nib isn't a therapist. If a message sounds like you're in danger, Nib shows a
helpline card.

## Sync

| | Google Drive | Your own server |
|---|---|---|
| Set up | Sign in with Google | One Docker image ([guide](https://github.com/NOVACOAX/chirp-journal-server)) |
| End-to-end encrypted | No, only vault entries are | Yes |
| Needs a Chirp account | Yes | No |

## Build it

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install),
Android Studio or Xcode, and a Firebase project of your own, which
[CONTRIBUTING.md](CONTRIBUTING.md) walks through.

```bash
git clone --recurse-submodules https://github.com/NOVACOAX/chirp-journal.git
cd chirp-journal
flutter pub get
flutter run
```

For an iPhone, run `scripts/build_ios_ai.sh` first. It builds the AI library
and needs CMake and Ninja.

```bash
flutter analyze                                             # static analysis
flutter test                                                # tests
dart run build_runner build --delete-conflicting-outputs    # after changing a Hive model
```

## How it's built

Flutter, with GetX for state and navigation and Hive for storage on the
phone. The AI runs on [llama.cpp](https://github.com/ggml-org/llama.cpp) and
Cactus. [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains accounts,
storage, sync, encryption and the AI. Planned work and decisions are in
[docs/ROADMAP.md](docs/ROADMAP.md).

## Contributing

Contributions are welcome. [CONTRIBUTING.md](CONTRIBUTING.md) covers setting
up your own Firebase project, running the tests and the conventions;
[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) explains how the app is built.
Please follow the [code of conduct](CODE_OF_CONDUCT.md), and report security
problems privately as described in [SECURITY.md](SECURITY.md).

## Contact

- **Questions and bug reports**: [GitHub Issues](https://github.com/NOVACOAX/chirp-journal/issues)
- **Website**: [chirp.magpiethebrand.com](https://chirp.magpiethebrand.com)
- **GitHub**: [novacoax/chirp-journal](https://github.com/novacoax/chirp-journal)

## License

The source code is licensed under the [GNU General Public License v3.0 or later](LICENSE), with an extra permission to distribute through app stores. Nib the magpie (`mascot/` and the code that draws Nib) and the welcome-screen images are licensed under [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/), so they can't be used commercially; a fork sold or distributed commercially must remove them. The Chirp Journal, MAgPIE and Nib names, the app icon and the logos are trademarks and aren't licensed, and the Unsplash photos belong to their photographers. See [NOTICE.md](NOTICE.md) for the details.
