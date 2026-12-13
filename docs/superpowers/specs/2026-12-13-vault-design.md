# The vault (Phase 5)

Date: 2026-12-13. Status: design, builder-checked, waiting for the writer's
approval.

## Why

The writer wants a place for the tea and the rants that **people who pick up
the phone** can't get into. Some of those people know the phone's password,
and some have their own fingerprint enrolled on it, like a partner (writer,
2026-12-13). So the vault must not trust anything the phone itself trusts:
not the phone's PIN, and not "a fingerprint matched", since Android and iOS
don't say whose finger it was.

What the app has today (Phase 3.4, "Private"):

- `JournalModel.privacyLevel` (HiveField 19): `1` means private. Private
  entries are left out of Home, Media, Calendar, search, the mood charts, On
  This Day, prompts, notifications and the map, using `journalEntriesList`
  (not private) and `privateEntriesList` (private) in
  `lib/shared/variables.dart`, split in
  `JournalEntriesController.updateJournalEntriesList`.
- The drawer item **Private** (`lib/screens/private/private_screen.dart`)
  opens with `authenticatePrivate()` (`lib/services/private_auth.dart`), which
  accepts any enrolled fingerprint **or the phone's PIN**. So anyone who knows
  the phone PIN gets in.
- Nothing is encrypted. Google Drive sync uploads private entries in plain
  JSON. The self-hosted server gets them end-to-end encrypted with the
  journal key and marked `locked`, so API keys without `records:read-locked`
  never see them, but anyone who signs in with the account password does.
- Rants and tea can be kept private ("Keep it private"; settings "Always keep
  rants private" and "Always keep tea private", `AppData` fields 24 and 25).
- The streak and badges already count private entries (`allJournalEntries`).

The roadmap entry (Phase 5) and the 2026-12-08 decision: hidden entries are
encrypted on the phone with a vault key, media too; after unlocking they show
in the list, search, Home, Media, Calendar and mood analytics with a small
lock icon; a button at the top of the main screen locks and unlocks; sync
stays end-to-end encrypted; recovery must not let anyone bypass the vault,
and the app must say plainly that a lost key means lost entries.

## Goals

1. Entries the writer picks go into the vault: their text, mood, feelings,
   labels, place, people, kind, prompt and media are encrypted on the phone
   with a vault key.
2. The vault opens only with the writer's own **vault PIN** (6 or more
   digits), or with a fingerprint **only if the writer switches that on**.
   The phone's PIN never opens it.
3. While locked, nothing in the app gives away what is in the vault, or
   whether the writer uses it at all.
4. While unlocked, vault entries show everywhere other entries do, each with
   a small lock icon.
5. Vault entries and their media are encrypted with the vault key before
   they reach Google Drive or the self-hosted server, and nothing waiting to
   go into the vault syncs. A new phone opens the vault with the same PIN.
6. A **recovery code**, shown once at setup, replaces a forgotten PIN. Lose
   both and the vault entries are gone, and the app says so before setup.
7. Private (Phase 3.4) becomes the vault. Existing private entries move in.

## Non-goals

- **TOTP.** Dropped (writer, 2026-12-13). An authenticator on the same phone
  is in reach of the same people, and the phone can't check a code without
  keeping the secret next to the entries.
- Hiding that the app has a vault feature. The vault button is there for
  everyone; it says nothing about whether this writer uses it.
- A passphrase (letters) instead of a PIN. Digits only for now.
- Turning the whole vault off in one go. Entries come out one at a time with
  "Take out of vault".
- Giving API keys the vault key. No API key is handed a way into the vault
  (Claude's call; Phase 6 can add one when something needs it). A key with
  `records:read-locked` can still fetch the sealed entries and the
  PIN-wrapped vault key, so it is in the same spot as someone with the
  account (see Known limits).
- Guarding against someone technical who has the writer's Chirp account,
  Google account, or an API key with `records:read-locked` (writer agreed
  in the playback, 2026-12-13). See Known limits.
- One second a day clips in the vault (Claude's call: the clip screens and
  the movie maker read clips directly, and a hidden day would leave a hole in
  the movie).
- Protecting against someone with root access to an unlocked phone, or a
  forensic copy of it.

## Anti-goals (a failure even if it works)

- **A partner opens the vault** with their own fingerprint or the phone's PIN.
- **The vault leaks while locked**: an entry, a count, a photo, a place on
  the map, a search hit, a notification, a widget, a mood point, a prompt
  that changes on unlock, a recents-screen thumbnail, a PDF or ZIP.
- **The writer loses entries** to a bug: a failed encryption that deletes the
  plain copy, a sync race, an older app version overwriting a vault entry
  with an empty one, or the media cleanup deleting encrypted files.
- **Someone destroys the vault by guessing wrong.** Wrong PINs never wipe
  anything.
- **The vault locks in the writer's face** while they pick a photo or take
  one for a vault entry.

## Approaches

**A. Locked placeholder in the journal (picked; Claude's call, the writer
said "go with your pick").** A vault entry stays in the journal box as a
placeholder ("stub"): its id, `timestamp`, `updatedAt`, `deletedAt`
and `privacyLevel = 2` stay readable; everything else is sealed into one new
encrypted field. Its media files are encrypted on disk. Unlocking opens the
stubs into memory, like rant drafts (`DraftEntries`); locking drops them.
Sync, tombstones, the streak and media cleanup already handle it as an
ordinary entry, so they barely change. Trade-off: the date and last-changed
time of a vault entry can be read from the phone's raw storage or the Drive
copy. The app never shows them.

**B. A separate encrypted store.** Vault entries leave the journal for their
own box, so even dates are hidden. Sync, streak, tombstones, cleanup and
import would each need a second path, and Hive's built-in box encryption
(AES-CBC, keys in the clear) is weaker than the AES-GCM sync already uses.
Not picked: much more work and more places to lose data, for protection the
writer's threat doesn't need.

**C. Encrypt the whole journal.** Dropped: vault entries would still need a
key of their own, and every user's data would have to migrate for no gain
against people holding the phone.

## Design

### Keys

- **Vault key**: 32 random bytes, made once per account at setup. Entries
  and media are sealed with keys derived from it, the same way
  `JournalCipher` (`lib/services/sync/journal_crypto.dart`) derives from the
  journal key: AES-256-GCM for entries (bound to the entry id), the chunked
  `CJM1` format for media. Reusing `JournalCipher.fromJournalKey(vaultKey)`
  is fine, since the vault key is independent random bytes.
- **PIN copy**: the vault key wrapped (AES-256-GCM) with a key from
  PBKDF2-SHA256 of the PIN, with a random 16-byte salt. Iterations chosen so
  one unlock takes about half a second on a mid-range phone; use
  `cryptography_flutter`'s native PBKDF2 on Android and iOS (a PIN is ASCII
  digits, so the open non-ASCII question in `derivePasswordKeys` doesn't
  apply), the isolate fallback elsewhere.
- **Recovery copy**: a recovery code of 15 random bytes, shown as 24 base32
  characters in six groups of four (`K7QP-2M9X-…`). The vault key is wrapped
  with HKDF of the code (no slow KDF needed: it's 120 random bits).
- **Fingerprint copy** (only when switched on, per phone): the vault key
  wrapped by a hardware key that needs a **strong** biometric for every use,
  with **no fallback to the phone's PIN**, and that is destroyed when a
  fingerprint or face is added (Android Keystore:
  `setUserAuthenticationRequired(true)`,
  `setInvalidatedByBiometricEnrollment(true)`, `BiometricPrompt` with a
  `CryptoObject`, `BIOMETRIC_STRONG` only; iOS Keychain with
  `.biometryCurrentSet`). `local_auth` can't bind a key to a biometric, so
  this is a small native channel `chirp/vault` (Kotlin and Swift), like
  `chirp/video` (Claude's call: a plugin can't be trusted to keep the "no
  phone PIN" rule). When the hardware key is destroyed, the switch turns
  itself off and the next unlock asks for the PIN.
- **The `vault-key` record** syncs the PIN and recovery copies:
  `{format, kind: 'vault-key', vaultId, createdAt, updatedAt, pin: {salt,
  iterations, wrapped}, recovery: {wrapped}}`. Built like `stats-letgo`, so
  older app versions skip it. On the server it's pushed `locked: true`. It is
  also kept on the phone (Hive box `vault_<uid>`) so the vault works with
  sync off.
- In memory only while unlocked: the vault key and the opened entries.
  Nothing on disk ever holds the vault key unwrapped.

### Setting up

The vault button, "Move to vault" and "Keep it in the vault" open setup when
there is no vault yet.

1. One screen: what the vault does, and in plain words that **if you forget
   your vault PIN and lose your recovery code, the entries in the vault are
   gone for good; nobody, including us, can get them back**.
2. Choose a PIN (6 or more digits), type it again.
3. The recovery code, with "Write this down somewhere only you can find."
   No copy button (Claude's call: the clipboard is readable by other apps and
   keyboards). To continue, type the last group back.
4. Done. The line "Entries you made private are now in the vault" shows to
   everyone, whether they had any or not, so it gives nothing away.

Before making a vault, the app syncs once if any sync is on. If a
`vault-key` record already exists (another phone made one), setup is
replaced by "Unlock your vault" with that vault's PIN. If two phones still
manage to make vaults at the same time while offline, the one with the
earlier `createdAt` wins everywhere; the other phone keeps its own key
locally until the writer unlocks the winning vault once, then re-seals its
entries with the winning key and forgets its own.

### Unlocking and locking

- **Vault button** at the top of the main screen (`TopLevelWrapper`), for
  everyone: a closed lock while locked or not set up, an open lock while
  unlocked. Tapping it sets up, unlocks or locks.
- **Unlock screen**: a PIN pad, "Use fingerprint" when switched on, and
  "Forgot PIN?" (recovery code, then a new PIN).
- **Wrong PINs**: after 5 wrong in a row, wait 30 seconds; each further
  wrong PIN doubles the wait, up to 1 hour. The count and the wait survive
  restarts (kept in `flutter_secure_storage`). Nothing is ever wiped.
- **Locks** when: the writer taps the button; the app goes to the background;
  5 minutes without a touch (Settings: 1, 5 or 15 minutes); sign-out. While
  the app itself has the camera, photo or file picker, a share sheet or a
  permission dialog open, going to the background doesn't lock (one shared
  "the app sent you here" flag, Claude's call).
- **On lock**: save and close any editor showing a vault entry (in the
  two-pane layout too), forget the vault key and the opened entries, delete
  the decrypted media (below), rebuild the lists and the search index.
- **Recents screen**: while unlocked, the app's thumbnail is blank (Android
  13+: `setRecentsScreenshotEnabled(false)`; older Android: `FLAG_SECURE`
  while unlocked; iOS: a cover view on resign-active), Claude's call.

### On the phone

- **New Hive field** on `JournalModel`: `@HiveField(23) String? sealed`,
  the whole entry as JSON, AES-GCM sealed with the vault key, bound to the
  entry id. A stub has `privacyLevel = 2`, `sealed` set, readable `id`,
  `timestamp`, `updatedAt`, `deletedAt`, **only its encrypted media file
  names** in `images`, `videos` and `audio`, and the new
  `@HiveField(24) writtenDays`: the days its tea "Add update" headings were
  written (`writtenDays` in `lib/services/streaks.dart` reads those from the
  entry text, which a stub seals), so the streak is the same locked and
  unlocked and never spends a freeze because of the vault (Claude's call).
  Everything else is empty or null (text, mood, feelings, labels, place,
  people, kind, `promptId`, `backgroundId`, `favorite`, `pinned`).
- **Encrypted media** files get new random names ending `.cjm`, in the same
  folders as plain media. Because the stub lists them, sync uploads them and
  the media cleanup keeps them. Thumbnails, the places sweep and anything
  else that reads media skip stubs.
- **`VaultEntries`** (new, like `DraftEntries`): the opened entries, by id,
  in memory. `JournalEntriesController.saveEntriesToLocalStorage` sends a
  vault entry's saves here; it re-seals the entry into its stub, bumps
  `updatedAt` and writes the stub. `findEntry` looks here after drafts.
- **Decrypted media** while unlocked go into the normal media folders under
  their original names, so every viewer works unchanged. Each name is
  recorded (before the file is written) in a list in secure storage; lock
  deletes them, and so does start-up, in case the app was killed while
  unlocked. Photos and voice notes are decrypted in the background on
  unlock; videos when opened, with a progress ring (Claude's call: videos can
  be large). Media added to an unlocked vault entry is encrypted into the
  vault as soon as it is saved. Thumbnails of vault photos are deleted on
  lock too.
- **Moving in** ("Move to vault" in the editor menu, "Keep it in the vault"
  for rants and tea, the two "Always put … in the vault" settings) never
  asks for the PIN (Claude's call: putting something away should be
  instant). If there is no vault yet, setup comes first. Otherwise the entry
  becomes `privacyLevel = 1` at once (hidden, the editor closes), and is
  sealed straight away if the vault is unlocked, or at the next unlock if
  not. Sealing: encrypt each media file, check the encrypted file opens,
  write the stub, and only then delete the plain files and their
  thumbnails. A failure part way leaves the entry as it was, still hidden.
  An entry still open in an editor is sealed when that editor closes.
- **Taking out** ("Take out of vault", unlocked only): decrypt the media to
  plain files, write the plain entry with `privacyLevel = 0` and a new
  `updatedAt`, then delete the encrypted files.
- **`privacyLevel = 1`** now means "waiting to go into the vault": hidden
  exactly like a stub, **never synced** while it waits (Claude's call: the
  vault promises nothing plain reaches Drive), and sealed the next time the
  vault is unlocked. That covers existing private entries, ZIP imports with
  private or vault entries, entries from older app versions, and tea: a tea
  entry starts at level 1 as today, so it is hidden from the first save,
  stays on this phone while it is written, and goes into the vault unless
  the writer picks **Keep it** (dismissing the sheet means the vault, as it
  meant private before). Without a vault, level-1 entries stay hidden until
  setup.

### What shows where

| Place | Locked | Unlocked |
|---|---|---|
| Home list, Pinned, Media, Calendar, Map, search, mood analytics | no vault entries | vault entries with a lock icon |
| Editor | n/a | lock icon in the top bar; "Take out of vault" in the menu |
| Streak, streak calendar | count vault days; show nothing else | same |
| Badge progress and earning | only entries outside the vault | vault entries too |
| On This Day, notifications, prompt history and mood lean, widget, Share to Chirp | never vault entries | never vault entries |
| PDF and ZIP export | never | only if "Include vault entries" is ticked (off each time) |

- The streak counts a vault entry's days (the stub's `timestamp` and
  `writtenDays`), as private entries count today (agreed in the playback).
  The streak calendar marks the day written with nothing more.
- Badges count only what is visible at the time (Claude's call), so a count
  like "87/100 entries" never gives away hidden entries. The streak badges
  follow the streak. Earned badges never go away, so this can only delay a
  badge until the next unlock.
- Today's prompt and its mood lean only ever read entries outside the vault,
  so the Home card never changes on unlock.
- The search index gets vault entries on unlock and drops them on lock. A
  **Vault** search filter shows only while unlocked.
- Exports with "Include vault entries" ticked hold the entries **decrypted**
  (Claude's call: a PDF has to be readable anyway, and a sealed ZIP would
  need a new import path). The tick box says "Anyone who opens this file can
  read these entries." On import, they come back waiting for the vault
  (`privacyLevel = 1`). A sealed backup can come later.
- The **Private** drawer item and screen are removed. "Make private" becomes
  "Move to vault"; "Keep it private" becomes "Keep it in the vault"; the two
  settings become "Always put rants in the vault" and "Always put tea in the
  vault" (same `AppData` fields).

### Settings › Vault

Change PIN (needs the current PIN), Use fingerprint (off by default; turning
it on warns "Anyone whose fingerprint or face is set up on this phone will be
able to open your vault", then asks for the PIN), Lock after (1, 5 or 15
minutes), Make a new recovery code (needs the PIN; the old code stops
working). "Forgot PIN?" on the unlock screen sets a new PIN from the
recovery code. All of these update the `vault-key` record. They re-wrap the
same vault key; nothing is re-encrypted, so the app stops accepting the old
PIN or code, but an old copy of the record still opens with it (see Known
limits).

### Sync

- A stub syncs as an ordinary record, so `SyncEngine` merges it by
  `updatedAt` without the vault key, and sync keeps running while locked.
  Server records for stubs are `locked: true` (already true for
  `privacyLevel > 0`). On the server, the stub is sealed with the journal key
  on top, so its date is hidden from the server too.
- The `vault-key` record is pushed before any stub. Its merge keeps the
  earliest `createdAt`, then the latest `updatedAt` (PIN or recovery
  changes).
- **Old plain copies**: when an entry moves into the vault, its Drive record
  file is deleted and re-created, not updated in place, so Drive's revision
  history doesn't keep the plain text. The `vault-key` record file is
  replaced the same way when the PIN or recovery code changes. The plain media files are deleted from
  Drive and the server once no record lists their hash.
- **Guard against older app versions**: an incoming record with
  `privacyLevel = 2` and no `sealed` never replaces a local stub (an older
  version editing an empty stub would otherwise wipe the entry everywhere).
- A phone that has stubs but hasn't unlocked yet (a new phone) shows nothing
  until the writer enters the PIN.
- Sign-out locks the vault and deletes this phone's fingerprint copy for
  that account.
- **Android Auto Backup** (the manifest doesn't set `allowBackup`, so it is
  on): leave out the secure-storage files (wrong-PIN count, the decrypted
  media list; Keystore-backed values don't restore anyway). Sealed data may
  back up. Claude's call.

## Known limits (accepted)

The writer guards against people holding the phone (2026-12-13). These are
outside that, and the docs and Settings › Vault help say so:

- A 6-digit PIN can be guessed on a computer by someone technical who gets
  the `vault-key` record: from the writer's Google account (Drive), the
  Chirp account password (server), or an API key with
  `records:read-locked`. The app's wrong-PIN waits don't apply there. A
  longer PIN makes it much harder.
- Changing the PIN or the recovery code doesn't re-encrypt anything; an old
  copy of the record (a phone that hasn't synced, a server backup) still
  opens with the old one.
- The date and last-changed time of each vault entry, and its tea update
  days, can be read from the phone's raw storage and the Drive copy.

## Older app versions (accepted)

Versions already released show stubs as empty private entries and can't open
them. The guard above stops them destroying a vault entry, but a phone left
on an old version can't see vault entries at all. Same stance as rant and
tea (writer, 2026-12-09): the app ships to the Play internal track, so
updating one's phones closes the gap. Vault data can't be read by older
versions, so the commits are `feat!` and the next release is a major
version.

## Constraints

- HiveField numbers never reused; `sealed` is 23, `writtenDays` is 24.
  Regenerate adapters with build_runner. Next `AppData` field for the lock
  time: 28.
- Anything that changes an entry outside `JournalEntriesController` bumps
  `updatedAt`.
- Read the account with `AccountService.instance.uid`.
- Never delete a plain copy before its encrypted copy is written and checked.
- `flutter analyze` clean. Tests: PIN, recovery and fingerprint-free unlock
  round trips; wrong PIN; seal and open a stub; media round trip; moving in
  and out (including a failure part way); `privacyLevel = 1` moving in;
  every row of the "What shows where" table while locked; the decrypted-media
  sweep on start; the older-version guard; the `vault-key` merge; wrong-PIN
  delays.
- Tested on the Pixel_8 emulator (fingerprint with `adb emu finger touch`)
  and, where possible, the iOS simulator (Face ID). Not on the writer's
  phone without asking: device tests wipe the app's data.

## Left to the builder

- Exact PBKDF2 iteration count after timing it on the emulator.
- How the native channel's API is shaped, and how the "the app sent you
  here" flag is set around pickers.
- Wording of the screens, except the loss warning and the fingerprint
  warning above, which keep their meaning.
- Lock icon placement on rows and cards.

## Calls Claude made (for the writer to check)

1. Approach A, readable dates on stubs.
2. Wrong PINs: waits that double from 30 s to 1 h after 5 wrong; never wipe.
3. Lock after 5 minutes idle by default; pickers and the camera don't lock.
4. Blank recents-screen thumbnail while unlocked.
5. No copy button for the recovery code; type the last group back.
6. Vault button shown to everyone, and a setup line that reads the same
   whether or not there were private entries.
7. Streak counts vault days (tea update days too); badges count only what
   is visible; prompts and the mood lean ignore the vault.
8. No API key is given the vault key; clips can't go in the vault.
9. Own native channel for fingerprint unlock, with no phone-PIN fallback.
10. Videos decrypt when opened; photos and voice notes on unlock.
11. Putting an entry in the vault never asks for the PIN; it hides at once
    and is sealed at the next unlock. Entries waiting for that never sync.
12. Tea starts hidden and goes into the vault unless you pick Keep it.
13. Exports with vault entries ticked are readable files, with a warning.
14. Changing the PIN doesn't re-encrypt anything.
