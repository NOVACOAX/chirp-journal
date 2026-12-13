import 'dart:async';
import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/journal_import.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/sync/sync_backend.dart' show entryMedia;
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/services/vault/vault_stub.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';

/// The vault entries opened while the vault is unlocked, by id, in memory
/// only, like `DraftEntries` holds rants. The box keeps each one as a
/// sealed stub; saving an opened entry re-seals it into its stub.
class VaultEntries {
  VaultEntries._();

  static JournalCipher? _cipher;
  static String? _vaultId;
  static int _generation = 0;

  static final Map<String, JournalModel> _open = {};

  /// Every id opened since the vault last unlocked, including ones sync
  /// has since dropped, so lock still closes what shows them.
  static final Set<String> _shown = {};
  static final Map<String, VaultMediaMap> _media = {};

  /// The `sealed` value each opened entry was read from or last written
  /// as, so a stub changed by sync is opened again.
  static final Map<String, String> _sealedOf = {};

  /// Stubs that could not be opened (damaged), by their `sealed` value.
  static final Map<String, String> _failed = {};
  static final Set<String> _opening = {};
  static final Set<String> _otherVaultStubs = {};

  /// Per-entry chains, so two saves of one entry never race.
  static final Map<String, Future<void>> _busy = {};

  static void open(JournalCipher c, String vaultId) {
    close();
    _cipher = c;
    _vaultId = vaultId;
  }

  /// Forgets every opened entry and the key.
  static void close() {
    _generation++;
    _cipher = null;
    _vaultId = null;
    _open.clear();
    _shown.clear();
    _media.clear();
    _sealedOf.clear();
    _failed.clear();
    _opening.clear();
    _otherVaultStubs.clear();
    _busy.clear();
  }

  static bool get isOpen => _cipher != null;
  static String? get vaultId => _vaultId;
  static bool contains(String id) => _open.containsKey(id);

  /// Whether [id] was opened since the vault last unlocked, even if sync
  /// has dropped it since.
  static bool wasShown(String id) => _shown.contains(id);
  static JournalModel? get(String id) => _open[id];
  static Iterable<JournalModel> get all => _open.values;

  /// Stubs on this phone sealed with another vault's key (two phones made
  /// vaults at once). They stay closed.
  static Set<String> get otherVaultStubs => Set.unmodifiable(_otherVaultStubs);

  /// The opened entry's media map (plain name → encrypted name and kind).
  static VaultMediaMap mediaOf(String id) => Map.of(_media[id] ?? const {});

  /// Completes when every save, seal and take-out in flight has finished.
  static Future<void> settle() async {
    while (_busy.isNotEmpty) {
      await Future.wait(_busy.values.toList());
    }
  }

  static Future<T> _serial<T>(String id, Future<T> Function() work) {
    final previous = _busy[id] ?? Future<void>.value();
    final next = previous.then((_) => work());
    final done = next.then<void>((_) {}, onError: (_) {});
    _busy[id] = done;
    done.whenComplete(() {
      if (identical(_busy[id], done)) _busy.remove(id);
    });
    return next;
  }

  static JournalCipher get _c =>
      _cipher ?? (throw StateError('The vault is locked'));

  /// Opens every stub of this vault in [entries] and starts decrypting
  /// their media. Stubs of another vault go in [otherVaultStubs]; damaged
  /// ones stay closed.
  static Future<void> openAll(Iterable<JournalModel> entries) async {
    final cipher = _c, vault = _vaultId, generation = _generation;
    final items = <VaultMediaItem>[];
    final mine = <JournalModel>[];
    // * Marked before the first await, so a list rebuild meanwhile doesn't
    // * open them twice.
    for (final stub in entries.toList()) {
      final id = stub.id, sealed = stub.sealed;
      if (id == null || sealed == null || !stub.isVaultStub) continue;
      if (stub.isDeleted || _opening.contains(id)) continue;
      if (vaultIdOf(sealed) != vault) {
        _otherVaultStubs.add(id);
        continue;
      }
      _opening.add(id);
      mine.add(stub);
    }
    for (final stub in mine) {
      final id = stub.id!, sealed = stub.sealed!;
      try {
        final opened = await openPayload(cipher, stub);
        if (generation != _generation) return;
        _open[id] = opened.entry;
        _shown.add(id);
        _media[id] = opened.media;
        _sealedOf[id] = sealed;
        _failed.remove(id);
        for (final m in opened.media.entries) {
          items.add((plain: m.key, enc: m.value.enc, kind: m.value.kind));
        }
      } catch (e) {
        if (generation != _generation) return;
        _failed[id] = sealed;
        debugPrint('Could not open vault entry $id: $e');
      } finally {
        _opening.remove(id);
      }
    }
    if (generation != _generation || items.isEmpty) return;
    VaultMediaQueue.isRunning
        ? VaultMediaQueue.add(items)
        : VaultMediaQueue.start(cipher, items);
  }

  /// Called with the live box entries on every list rebuild. Drops opened
  /// entries whose stub is gone, deleted or no longer a stub (taken out on
  /// another phone), and returns stubs of this vault that need opening:
  /// new ones, and ones sync changed.
  static List<JournalModel> reconcile(Iterable<JournalModel> live) {
    if (!isOpen) return const [];
    final byId = {
      for (final e in live)
        if (e.id != null) e.id!: e,
    };
    for (final id in _open.keys.toList()) {
      final here = byId[id];
      if (here == null || !here.isVaultStub) {
        if (_busy.containsKey(id)) continue;
        _open.remove(id);
        _media.remove(id);
        _sealedOf.remove(id);
      }
    }
    return [
      for (final e in byId.values)
        if (e.isVaultStub &&
            !_opening.contains(e.id) &&
            !_busy.containsKey(e.id) &&
            !_otherVaultStubs.contains(e.id) &&
            _failed[e.id] != e.sealed &&
            _sealedOf[e.id] != e.sealed)
          e,
    ];
  }

  /// Saves [opened] into its stub: encrypts media it lists that the vault
  /// doesn't hold yet, deletes encrypted copies of media it no longer
  /// lists, seals it and writes the stub with a new `updatedAt`. With
  /// `privacyLevel == 0` it is taken out instead.
  static Future<void> save(JournalModel opened) {
    if (opened.privacyLevel == 0) return takeOut(opened);
    final id = opened.id!;
    return _serial(id, () async {
      final cipher = _c, vault = _vaultId!, generation = _generation;
      final before = _media[id] ?? const {};
      final media = <String, ({String enc, Filetype kind})>{};
      final created = <File>[];
      final listed = entryMedia(opened).toList();
      try {
        for (final m in listed) {
          final kind = Filetype.values.byName(m.kind.name);
          final known = before[m.name];
          if (known != null) {
            media[m.name] = known;
            continue;
          }
          final enc = newEncryptedName();
          final target = vaultMediaFile(kind, enc)!;
          await encryptChecked(cipher, vaultMediaFile(kind, m.name)!, target);
          created.add(target);
          media[m.name] = (enc: enc, kind: kind);
        }
        opened.privacyLevel = 2;
        final now = DateTime.now();
        final sealed = await sealPayload(cipher, vault, opened, media);
        final stub = makeStub(opened, sealed, media, now);
        if (generation == _generation) {
          _sealedOf[id] = sealed;
          _media[id] = media;
          _open[id] = opened;
          _shown.add(id);
        }
        await journalBox.put(id, stub);
        opened.updatedAt = now;
      } catch (e) {
        for (final file in created) {
          await _deleteQuietly(file);
        }
        rethrow;
      }
      // * The new plain files are now decrypted copies, deleted on lock.
      for (final m in listed) {
        if (!before.containsKey(m.name)) {
          await DecryptedMedia.track(m.name, media[m.name]!.kind);
        }
      }
      for (final gone in before.entries) {
        if (media.containsKey(gone.key)) continue;
        final enc = vaultMediaFile(gone.value.kind, gone.value.enc);
        if (enc != null) await _deleteQuietly(enc);
        await DecryptedMedia.untrack(gone.key);
      }
    });
  }

  /// Seals a waiting (level 1) entry [plain] into the vault: encrypts and
  /// checks every media file, then writes the stub. Its plain files become
  /// decrypted copies, deleted on lock. On any failure nothing is written,
  /// [plain] is untouched and the error is rethrown.
  static Future<void> sealWaiting(JournalModel plain) {
    final id = plain.id!;
    return _serial(id, () async {
      final cipher = _c, vault = _vaultId!, generation = _generation;
      final media = <String, ({String enc, Filetype kind})>{};
      final created = <File>[];
      final JournalModel opened;
      try {
        for (final m in entryMedia(plain)) {
          if (media.containsKey(m.name)) continue;
          final kind = Filetype.values.byName(m.kind.name);
          final enc = newEncryptedName();
          final target = vaultMediaFile(kind, enc)!;
          await encryptChecked(cipher, vaultMediaFile(kind, m.name)!, target);
          created.add(target);
          media[m.name] = (enc: enc, kind: kind);
        }
        opened = chirpEntryFromJson(plain.toJson())!
          ..privacyLevel = 2
          ..lastBackup = null
          ..localChanges = null;
        final now = DateTime.now();
        final sealed = await sealPayload(cipher, vault, opened, media);
        final stub = makeStub(opened, sealed, media, now);
        opened.updatedAt = now;
        if (generation == _generation) {
          _sealedOf[id] = sealed;
          _media[id] = media;
          _open[id] = opened;
          _shown.add(id);
        }
        try {
          await journalBox.put(id, stub);
        } catch (_) {
          _open.remove(id);
          _media.remove(id);
          _sealedOf.remove(id);
          rethrow;
        }
      } catch (e) {
        for (final file in created) {
          await _deleteQuietly(file);
        }
        rethrow;
      }
      // * Only after the stub is written: tracked files are deleted on lock.
      for (final m in media.entries) {
        await DecryptedMedia.track(m.key, m.value.kind);
      }
    });
  }

  /// Takes [opened] out of the vault: makes sure every plain file is on
  /// disk, writes the plain entry (`privacyLevel` 0, new `updatedAt`),
  /// then deletes the encrypted files.
  static Future<void> takeOut(JournalModel opened) {
    final id = opened.id!;
    return _serial(id, () async {
      final cipher = _c;
      final media = _media[id] ?? const {};
      for (final m in media.entries) {
        await _ensurePlain(cipher, m.key, m.value.enc, m.value.kind);
      }
      opened
        ..privacyLevel = 0
        ..sealed = null
        ..updateDays = []
        ..updatedAt = DateTime.now();
      _open.remove(id);
      _shown.remove(id);
      _media.remove(id);
      _sealedOf.remove(id);
      await journalBox.put(id, opened);
      for (final m in media.entries) {
        await DecryptedMedia.untrack(m.key);
        final enc = vaultMediaFile(m.value.kind, m.value.enc);
        if (enc != null) await _deleteQuietly(enc);
      }
    });
  }

  /// Moves [stub], sealed by a retired vault whose key [old] opens, into
  /// this vault: decrypts its media with [old], seals it again with this
  /// vault's key, then deletes the old encrypted files.
  static Future<void> adoptStub(JournalCipher old, JournalModel stub) async {
    final cipher = _c;
    final opened = await openPayload(old, stub);
    for (final m in opened.media.entries) {
      final target = vaultMediaFile(m.value.kind, m.key)!;
      if (await target.exists()) continue;
      final source = vaultMediaFile(m.value.kind, m.value.enc)!;
      await DecryptedMedia.track(m.key, m.value.kind);
      final part = File('${target.path}.vaultpart');
      try {
        await old.decryptFile(source, part);
        await part.rename(target.path);
      } catch (e) {
        await _deleteQuietly(part);
        rethrow;
      }
    }
    if (!identical(cipher, _cipher)) throw StateError('The vault locked');
    await sealWaiting(opened.entry);
    _otherVaultStubs.remove(stub.id);
    for (final m in opened.media.values) {
      final enc = vaultMediaFile(m.kind, m.enc);
      if (enc != null) await _deleteQuietly(enc);
    }
  }

  /// Deletes the opened entry [id]: its plain and encrypted media, then
  /// tombstones the stub.
  static Future<void> delete(String id) => _serial(id, () async {
    final media = _media[id] ?? const {};
    _open.remove(id);
    _media.remove(id);
    _sealedOf.remove(id);
    final stub = journalBox.get(id);
    if (stub != null && !stub.isDeleted) {
      stub.markDeleted(DateTime.now());
      await journalBox.put(id, stub);
    }
    for (final m in media.entries) {
      final plain = vaultMediaFile(m.value.kind, m.key);
      if (plain != null) await deleteMediaAndDerived(plain, m.value.kind);
      await DecryptedMedia.untrack(m.key);
      final enc = vaultMediaFile(m.value.kind, m.value.enc);
      if (enc != null) await _deleteQuietly(enc);
    }
  });

  /// Waits for the queue to decrypt [plain]; decrypts it here if it still
  /// isn't on disk. Throws [VaultMediaException] when it can't be.
  static Future<void> _ensurePlain(
    JournalCipher cipher,
    String plain,
    String enc,
    Filetype kind,
  ) async {
    await VaultMediaQueue.ready(plain);
    final target = vaultMediaFile(kind, plain)!;
    if (await target.exists()) return;
    final source = vaultMediaFile(kind, enc)!;
    if (!await source.exists()) {
      throw VaultMediaException('Vault copy of $plain is missing');
    }
    await DecryptedMedia.track(plain, kind);
    final part = File('${target.path}.vaultpart');
    try {
      await cipher.decryptFile(source, part);
      await part.rename(target.path);
    } catch (e) {
      await _deleteQuietly(part);
      throw VaultMediaException('Could not decrypt $plain: $e');
    }
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // * Unlisted, so the media cleanup gets it later.
    }
  }
}
