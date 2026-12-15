import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/badges.dart' show mergeEarned;
import 'package:chirp_journal/services/journal_import.dart';
import 'package:chirp_journal/services/sync/sync_backend.dart';
import 'package:chirp_journal/services/vault/vault_key_record.dart';
import 'package:crypto/crypto.dart';

/// The journal on this phone, tombstones included.
abstract class SyncEntryStore {
  JournalModel? get(String id);
  List<JournalModel> get all;
  Future<void> putAll(List<JournalModel> entries);
  Future<void> deleteAll(List<String> ids);

  /// Media files arrived for entries already in the store.
  void mediaChanged();
}

/// Where this phone keeps each media file.
abstract class SyncMediaStore {
  File file(String name, SyncMediaKind kind);
}

/// The let-go log on this phone: only the times rants were let go.
abstract class SyncLetGoStore {
  Set<int> read();

  /// Stores [times], which hold every time [read] gave and maybe more.
  Future<void> write(Set<int> times);
}

/// The earned badges on this phone: badge id to the earliest time it was
/// earned (UTC milliseconds).
abstract class SyncBadgeStore {
  Map<String, int> read();

  /// Merges [earned] in: every badge kept, the earliest time for each.
  Future<void> write(Map<String, int> earned);
}

/// The people pages on this phone, as [PeopleRecords].
abstract class SyncPeopleStore {
  PeopleRecords read();

  /// Takes [merged], which holds every record [read] gave, maybe newer.
  Future<void> write(PeopleRecords merged);
}

/// The vault-key record on this phone: the vault key wrapped with the PIN
/// and the recovery code, never the key itself.
abstract class SyncVaultKeyStore {
  VaultKeyRecord? read();

  /// Takes [record], which won the merge ([pickVaultKey]): a newer copy of
  /// this vault, or an earlier vault that this phone's must join.
  Future<void> write(VaultKeyRecord record);
}

/// Small persistent key-value store for sync bookkeeping on this phone.
abstract class SyncStateStore {
  Object? read(String key);

  /// Writes [value], or removes [key] when [value] is null.
  Future<void> write(String key, Object? value);
  Iterable<String> get keys;
}

/// The part of [inner] whose keys start with [prefix], so each backend
/// keeps its own cursor and sync marks in one store.
class PrefixedSyncStateStore implements SyncStateStore {
  PrefixedSyncStateStore(this.inner, this.prefix);

  final SyncStateStore inner;
  final String prefix;

  @override
  Object? read(String key) => inner.read('$prefix$key');

  @override
  Future<void> write(String key, Object? value) =>
      inner.write('$prefix$key', value);

  @override
  Iterable<String> get keys => inner.keys
      .where((k) => k.startsWith(prefix))
      .map((k) => k.substring(prefix.length));
}

/// What one sync run did.
class SyncReport {
  int pulled = 0;
  int pushed = 0;
  int downloaded = 0;
  int uploaded = 0;

  /// Media that could not be transferred. Sync tries them again next time.
  final failures = <({String name, String reason})>[];
}

/// A random id for this install, used to tell devices apart.
String newDeviceId([Random? random]) {
  final r = random ?? Random.secure();
  return List.generate(
    16,
    (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();
}

/// Merges this phone's journal with a [SyncBackend]:
///
/// - Last writer wins per entry, by `updatedAt`.
/// - Deletes travel as tombstones. A tombstone is removed everywhere only
///   when it is past [JournalModel.tombstoneLifetime] and every device seen
///   in [deviceActiveWindow] has synced since it was made.
/// - Media is stored once per content hash (MD5) and downloaded by hash.
/// - The let-go log is one record, merged as a set union, so no time is
///   ever lost.
/// - The earned badges are one record, merged keeping every badge and the
///   earliest time for each.
/// - The vault key is one record, merged by [pickVaultKey] and pushed
///   before any entry, so a vault entry never arrives before its key.
/// - Entries waiting for the vault never leave the phone, and an older app
///   version's write of a vault entry (no `sealed`) never replaces it.
///
/// Run one engine per backend, one after another. Each has its own [state];
/// [hashes] (media file name to content hash) can be shared, since a file's
/// hash doesn't depend on the backend. A change pulled from one backend is
/// pushed to the next, so several backends stay in step through the phone.
class SyncEngine {
  SyncEngine({
    required this.backend,
    required this.entries,
    required this.media,
    required this.state,
    required this.hashes,
    required this.deviceId,
    required this.deviceName,
    this.retiredDeviceIds = const [],
    this.letGo,
    this.badges,
    this.people,
    this.vaultKey,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final SyncBackend backend;
  final SyncEntryStore entries;
  final SyncMediaStore media;
  final SyncStateStore state;
  final SyncStateStore hashes;
  final String deviceId;
  final String deviceName;

  /// Ids this phone went by before. Each is removed from the backend once,
  /// so the phone isn't listed twice.
  final List<String> retiredDeviceIds;

  /// The let-go log, or null to leave it out of this sync.
  final SyncLetGoStore? letGo;

  /// The earned badges, or null to leave them out of this sync.
  final SyncBadgeStore? badges;

  /// The people pages, or null to leave them out of this sync.
  final SyncPeopleStore? people;

  /// The vault-key record, or null to leave it out of this sync.
  final SyncVaultKeyStore? vaultKey;
  final DateTime Function() _clock;

  static const purgeInterval = Duration(days: 1);
  static const mediaCleanupInterval = Duration(days: 7);

  /// Unused media younger than this stays, in case another phone has just
  /// uploaded it for an entry it hasn't pushed yet.
  static const mediaGrace = Duration(days: 7);

  /// Devices not seen for this long no longer hold up tombstone purges.
  static const deviceActiveWindow = Duration(days: 90);

  static const _cursorKey = 'cursor';
  static const _lastPurgeKey = 'lastPurgeAt';
  static const _lastMediaCleanupKey = 'lastMediaCleanupAt';
  static const lastSyncKey = 'lastSyncAt';
  static String _syncedKey(String id) => 'synced/$id';
  static String _retiredKey(String id) => 'retired/$id';
  static String _hashKey(String name) => name;
  static String _pendingKey(String name) => 'pending/$name';

  /// How many let-go times the backend is known to hold. The log only
  /// grows, so a different count means there is something to send.
  static const _letGoPushedKey = 'letgo/pushed';

  /// The newest let-go record time seen or sent. The server ignores a
  /// write older than what it holds, so a push is never older than this.
  static const _letGoAtKey = 'letgo/at';

  /// [_badgesSignature] of the badges the backend is known to hold. A
  /// different signature means there is something to send.
  static const _badgesPushedKey = 'badges/pushed';

  /// The newest badges record time seen or sent, as [_letGoAtKey].
  static const _badgesAtKey = 'badges/at';

  /// The people records the backend is known to hold, and the newest time
  /// seen or sent, as for the badges.
  static const _peoplePushedKey = 'people/pushed';
  static const _peopleAtKey = 'people/at';

  /// [_vaultKeySignature] of the vault-key record the backend is known to
  /// hold, and the newest time seen or sent, as for the badges.
  static const _vaultKeyPushedKey = 'vaultkey/pushed';
  static const _vaultKeyAtKey = 'vaultkey/at';

  /// Syncs once. Entries in [resend] are pushed even if unchanged.
  Future<SyncReport> run({Iterable<String> resend = const []}) async {
    final report = SyncReport();
    final startedAt = _clock();

    final legacy = await backend.readLegacy();
    if (legacy.isNotEmpty) await _apply(legacy, report, markSynced: false);

    final pull = await backend.pull(state.read(_cursorKey) as String?);
    if (pull.fullScan) await _forgetSyncedMarks();
    await _apply(pull.records, report, markSynced: true);
    await _mergeLetGo(pull);
    await _mergeBadges(pull);
    await _mergePeople(pull);
    await _mergeVaultKey(pull);
    await state.write(_cursorKey, pull.cursor);
    // * After the pull, which marks entries matching the backend's copy as
    // * synced.
    for (final id in resend) {
      await state.write(_syncedKey(id), null);
    }

    await _downloadPending(report);
    // * Before any entry: other phones need the key for the vault's stubs.
    await _pushVaultKey();
    final pushedEverything = await _push(report);
    await _pushLetGo();
    await _pushBadges();
    await _pushPeople();
    if (legacy.isNotEmpty && pushedEverything) await backend.finishLegacy();

    await backend.putDevice(
      SyncDevice(id: deviceId, name: deviceName, lastSyncAt: startedAt),
    );
    for (final id in retiredDeviceIds) {
      if (id == deviceId || state.read(_retiredKey(id)) == true) continue;
      await backend.deleteDevice(id);
      await state.write(_retiredKey(id), true);
    }
    if (legacy.isEmpty) {
      await _purgeTombstones(startedAt);
      await _cleanUpMedia(startedAt);
    }
    await state.write(lastSyncKey, syncMillis(startedAt));
    return report;
  }

  // ── Pull ─────────────────────────────────────────────────────────────────

  /// After a full scan the backend's copy is known exactly, so every entry
  /// is compared again: one the backend lacks gets pushed.
  Future<void> _forgetSyncedMarks() async {
    for (final key
        in state.keys.where((k) => k.startsWith('synced/')).toList()) {
      await state.write(key, null);
    }
    await state.write(_letGoPushedKey, null);
    await state.write(_badgesPushedKey, null);
    await state.write(_peoplePushedKey, null);
    await state.write(_vaultKeyPushedKey, null);
  }

  /// Adds the backend's let-go times to this phone's. When the backend's
  /// copy lacks any of this phone's times, it is sent again.
  Future<void> _mergeLetGo(SyncPull pull) async {
    final store = letGo, remote = pull.letGo;
    if (store == null || remote == null) return;
    final local = store.read();
    final merged = {...local, ...remote};
    if (merged.length != local.length) await store.write(merged);
    if (pull.letGoUpdatedAt case final at?) await _seenLetGoAt(at);
    final remoteHasAll = remote.toSet().length == merged.length;
    await state.write(_letGoPushedKey, remoteHasAll ? merged.length : null);
  }

  Future<void> _seenLetGoAt(DateTime at) async {
    final last = state.read(_letGoAtKey);
    if (last is int && last >= syncMillis(at)) return;
    await state.write(_letGoAtKey, syncMillis(at));
  }

  /// Adds the backend's badges to this phone's, keeping the earliest time
  /// for each. When the backend's copy lacks any badge or has a later time,
  /// it is sent again.
  Future<void> _mergeBadges(SyncPull pull) async {
    final store = badges, remote = pull.badges;
    if (store == null || remote == null) return;
    final local = store.read();
    final merged = mergeEarned(local, remote);
    final signature = _badgesSignature(merged);
    if (signature != _badgesSignature(local)) await store.write(merged);
    if (pull.badgesUpdatedAt case final at?) await _seenBadgesAt(at);
    final remoteHasAll = _badgesSignature(remote) == signature;
    await state.write(_badgesPushedKey, remoteHasAll ? signature : null);
  }

  /// Merges the backend's people in, person by person; sends them again
  /// when the backend's copy is behind.
  Future<void> _mergePeople(SyncPull pull) async {
    final store = people, remote = pull.people;
    if (store == null || remote == null) return;
    final local = store.read();
    final merged = mergePeople(local, remote);
    final signature = _peopleSignature(merged);
    if (signature != _peopleSignature(local)) await store.write(merged);
    if (pull.peopleUpdatedAt case final at?) await _seenAt(_peopleAtKey, at);
    final remoteHasAll = _peopleSignature(remote) == signature;
    await state.write(_peoplePushedKey, remoteHasAll ? signature : null);
  }

  Future<void> _seenAt(String key, DateTime at) async {
    final last = state.read(key);
    if (last is int && last >= syncMillis(at)) return;
    await state.write(key, syncMillis(at));
  }

  static String _peopleSignature(PeopleRecords p) {
    final keys = p.keys.toList()..sort();
    return jsonEncode([
      for (final k in keys) [k, p[k]!['u'], p[k]!['deleted'] == true],
    ]);
  }

  /// Sends the people records when the backend's copy may differ.
  Future<void> _pushPeople() async {
    final store = people;
    if (store == null) return;
    final records = store.read();
    final signature = _peopleSignature(records);
    if (records.isEmpty || state.read(_peoplePushedKey) == signature) return;
    var at = _clock();
    final last = state.read(_peopleAtKey);
    if (last is int && syncMillis(at) <= last) {
      at = DateTime.fromMillisecondsSinceEpoch(last + 1);
    }
    await backend.pushPeople(records, at);
    await _seenAt(_peopleAtKey, at);
    await state.write(_peoplePushedKey, signature);
  }

  Future<void> _seenBadgesAt(DateTime at) async {
    final last = state.read(_badgesAtKey);
    if (last is int && last >= syncMillis(at)) return;
    await state.write(_badgesAtKey, syncMillis(at));
  }

  /// Takes the backend's vault-key record when [pickVaultKey] prefers it.
  /// When the backend's copy differs from the one this phone keeps, it is
  /// sent again.
  Future<void> _mergeVaultKey(SyncPull pull) async {
    final store = vaultKey, remote = pull.vaultKey;
    if (store == null) return;
    if (pull.vaultKeyUpdatedAt case final at?) await _seenVaultKeyAt(at);
    if (remote == null) return;
    final local = store.read();
    if (local == null || identical(pickVaultKey(local, remote), remote)) {
      await store.write(remote);
    }
    final kept = store.read();
    final remoteSig = _vaultKeySignature(remote);
    await state.write(
      _vaultKeyPushedKey,
      kept != null && _vaultKeySignature(kept) == remoteSig ? remoteSig : null,
    );
  }

  Future<void> _seenVaultKeyAt(DateTime at) async {
    final last = state.read(_vaultKeyAtKey);
    if (last is int && last >= syncMillis(at)) return;
    await state.write(_vaultKeyAtKey, syncMillis(at));
  }

  static String _vaultKeySignature(VaultKeyRecord record) =>
      jsonEncode(record.toJson());

  /// Every badge and its time, in a fixed order, to tell copies apart.
  static String _badgesSignature(Map<String, int> earned) => ([
    for (final e in earned.entries) '${e.key}:${e.value}',
  ]..sort()).join(',');

  /// Merges [records] into the journal. With [markSynced], entries that end
  /// up equal to the backend's copy are not pushed back.
  Future<void> _apply(
    List<SyncRecord> records,
    SyncReport report, {
    required bool markSynced,
  }) async {
    // * A backend can hold more than one copy of an entry; the newest wins.
    final newest = <String, SyncRecord>{};
    for (final record in records) {
      final id = record.entry.id;
      if (id == null) continue;
      final seen = newest[id];
      if (seen == null ||
          syncMillis(record.entry.updatedAt) >
              syncMillis(seen.entry.updatedAt)) {
        newest[id] = record;
      }
    }

    final toWrite = <JournalModel>[];
    final dropped = <({String name, SyncMediaKind kind})>[];
    for (final record in newest.values) {
      final id = record.entry.id!;
      final remoteMs = syncMillis(record.entry.updatedAt);
      final local = entries.get(id);
      final localMs = local == null ? null : syncMillis(local.updatedAt);
      // * This phone's version is newer: it stays unsynced and is pushed.
      if (localMs != null && localMs > remoteMs) continue;

      // * An older app version wrote over a stub it can't read: a vault
      // * entry without `sealed`, or a "not private" copy still listing the
      // * stub's .cjm files or as empty as the stub. It never replaces the
      // * stub, which goes back out later than it; a phone without the stub
      // * skips it and waits for the stub's phone to send it again.
      final incoming = record.entry;
      if (_olderVersionOverStub(incoming, local)) {
        if (local != null && local.isVaultStub) {
          local.updatedAt = DateTime.fromMillisecondsSinceEpoch(remoteMs + 1);
          await entries.putAll([local]);
        }
        continue;
      }

      for (final item in record.media.entries) {
        await _rememberRemoteHash(item.key, item.value);
      }
      if (localMs == null || remoteMs > localMs) {
        // * Moved to the vault here: a plain edit from a phone that hasn't
        // * heard yet keeps its text but stays waiting for the vault.
        if (local != null &&
            local.waitingForVault &&
            !incoming.isDeleted &&
            incoming.privacyLevel == 0) {
          incoming.privacyLevel = 1;
        }
        final keep = {for (final m in entryMedia(record.entry)) m.name};
        if (local != null) {
          dropped.addAll(
            entryMedia(local).where((m) => !keep.contains(m.name)),
          );
        }
        toWrite.add(record.entry);
      }
      if (markSynced) await state.write(_syncedKey(id), remoteMs);

      for (final m in entryMedia(record.entry)) {
        final hash = record.media[m.name];
        if (hash != null && !await media.file(m.name, m.kind).exists()) {
          await state.write(_pendingKey(m.name), {
            'hash': hash,
            'kind': m.kind.name,
          });
        }
      }
    }

    if (toWrite.isEmpty) return;
    await entries.putAll(toWrite);
    report.pulled += toWrite.length;

    // * Files the newer version no longer lists, unless another entry does.
    final inUse = {
      for (final entry in entries.all)
        for (final m in entryMedia(entry)) m.name,
    };
    for (final m in dropped) {
      if (inUse.contains(m.name)) continue;
      final file = media.file(m.name, m.kind);
      if (await file.exists()) await file.delete();
      await hashes.write(_hashKey(m.name), null);
      await state.write(_pendingKey(m.name), null);
    }
  }

  /// Whether [incoming] is an older app version's write over a vault stub.
  /// Those versions drop `sealed` and show a stub as an empty private
  /// entry, so their copy is a vault entry with no `sealed`, or one made
  /// not private that still lists `.cjm` files or is as empty as the stub
  /// [local]. Taking an entry out of the vault in this version writes the
  /// plain names and content, so it is never caught.
  static bool _olderVersionOverStub(
    JournalModel incoming,
    JournalModel? local,
  ) {
    if (incoming.isDeleted || incoming.sealed != null) return false;
    if (incoming.privacyLevel >= 2) return true;
    final media = entryMedia(incoming);
    if (media.any((m) => m.name.endsWith('.cjm'))) return true;
    final empty =
        (incoming.json == null || incoming.json!.isEmpty) &&
        incoming.mood == null &&
        media.isEmpty;
    return empty && local != null && local.isVaultStub;
  }

  Future<void> _downloadPending(SyncReport report) async {
    final pending = state.keys.where((k) => k.startsWith('pending/')).toList();
    var arrived = false;
    for (final key in pending) {
      final name = key.substring('pending/'.length);
      final value = state.read(key);
      if (value is! Map) {
        await state.write(key, null);
        continue;
      }
      final hash = value['hash'] as String;
      final kind = SyncMediaKind.values.byName(value['kind'] as String);
      final file = media.file(name, kind);
      if (await file.exists()) {
        await state.write(key, null);
        continue;
      }
      try {
        await backend.downloadMedia(hash, file);
        await _rememberLocalHash(name, file, hash);
        await state.write(key, null);
        report.downloaded++;
        arrived = true;
      } on SyncFileException catch (e) {
        report.failures.add((name: name, reason: e.reason));
        if (e.permanent) {
          // * Gone for good: other backends get the entry without it.
          await state.write(key, null);
          await hashes.write(_hashKey(name), null);
        }
      }
    }
    if (arrived) entries.mediaChanged();
  }

  // ── Push ─────────────────────────────────────────────────────────────────

  /// Pushes every entry changed since it was last synced. Returns false when
  /// some entry stays unsynced because its media failed to upload.
  Future<bool> _push(SyncReport report) async {
    var everything = true;
    for (final entry in entries.all) {
      final id = entry.id;
      if (id == null) continue;
      if (state.read(_syncedKey(id)) == syncMillis(entry.updatedAt)) continue;
      // * Nothing waiting for the vault leaves the phone, nor a vault entry
      // * that isn't sealed. Tombstones carry no content and always go.
      if (!entry.isDeleted &&
          (entry.waitingForVault ||
              (entry.privacyLevel >= 2 && entry.sealed == null))) {
        continue;
      }

      // * A copy, so an edit made while this runs is pushed next time
      // * instead of half now.
      final snapshot = chirpEntryFromJson(entry.toJson());
      if (snapshot == null) continue;
      final hashes = <String, String>{};
      var mediaFailed = false;
      for (final m in entryMedia(snapshot)) {
        final file = media.file(m.name, m.kind);
        final hash = await _hashFor(m.name, file);
        if (hash == null) continue; // * Not on this phone or the backend.
        try {
          if (!await backend.hasMedia(hash)) {
            if (!await file.exists()) {
              // * Known from another backend but not downloaded yet: wait
              // * for it rather than point this backend at a missing file.
              mediaFailed = true;
              continue;
            }
            await backend.uploadMedia(hash, file, fileName: m.name);
            report.uploaded++;
          }
          hashes[m.name] = hash;
        } on SyncFileException catch (e) {
          report.failures.add((name: m.name, reason: e.reason));
          mediaFailed = true;
        } on FileSystemException catch (e) {
          report.failures.add((name: m.name, reason: e.message));
          mediaFailed = true;
        }
      }
      // * Other phones must never see an entry before its media.
      if (mediaFailed) {
        everything = false;
        continue;
      }
      await backend.push(SyncRecord(snapshot, hashes));
      await state.write(_syncedKey(id), syncMillis(snapshot.updatedAt));
      report.pushed++;
    }
    return everything;
  }

  /// Sends the let-go log when the backend's copy may lack some of it. A
  /// phone that never let anything go sends nothing.
  Future<void> _pushLetGo() async {
    final store = letGo;
    if (store == null) return;
    final times = store.read();
    if (times.isEmpty || state.read(_letGoPushedKey) == times.length) return;
    // * Later than any copy seen, even when this phone's clock is behind.
    var at = _clock();
    final last = state.read(_letGoAtKey);
    if (last is int && syncMillis(at) <= last) {
      at = DateTime.fromMillisecondsSinceEpoch(last + 1);
    }
    await backend.pushLetGo(times.toList()..sort(), at);
    await _seenLetGoAt(at);
    await state.write(_letGoPushedKey, times.length);
  }

  /// Sends the earned badges when the backend's copy may differ. A phone
  /// with no badges sends nothing.
  Future<void> _pushBadges() async {
    final store = badges;
    if (store == null) return;
    final earned = store.read();
    final signature = _badgesSignature(earned);
    if (earned.isEmpty || state.read(_badgesPushedKey) == signature) return;
    // * Later than any copy seen, even when this phone's clock is behind.
    var at = _clock();
    final last = state.read(_badgesAtKey);
    if (last is int && syncMillis(at) <= last) {
      at = DateTime.fromMillisecondsSinceEpoch(last + 1);
    }
    await backend.pushBadges(earned, at);
    await _seenBadgesAt(at);
    await state.write(_badgesPushedKey, signature);
  }

  /// Sends this phone's vault-key record when the backend's copy may
  /// differ.
  Future<void> _pushVaultKey() async {
    final record = vaultKey?.read();
    if (record == null) return;
    final signature = _vaultKeySignature(record);
    if (state.read(_vaultKeyPushedKey) == signature) return;
    // * Later than any copy seen, even when this phone's clock is behind.
    var at = _clock();
    final last = state.read(_vaultKeyAtKey);
    if (last is int && syncMillis(at) <= last) {
      at = DateTime.fromMillisecondsSinceEpoch(last + 1);
    }
    await backend.pushVaultKey(vaultKeyPayload(record, at), at);
    await _seenVaultKeyAt(at);
    await state.write(_vaultKeyPushedKey, signature);
  }

  // ── Media hashes ─────────────────────────────────────────────────────────

  /// The content hash for media [name]: from the file when it is on this
  /// phone (cached by size and modification time), otherwise the hash the
  /// backend gave for it.
  Future<String?> _hashFor(String name, File file) async {
    final cached = hashes.read(_hashKey(name));
    final cachedMap = cached is Map ? cached : null;
    if (!await file.exists()) return cachedMap?['hash'] as String?;

    final stat = await file.stat();
    final mtime = stat.modified.millisecondsSinceEpoch;
    if (cachedMap != null &&
        cachedMap['size'] == stat.size &&
        cachedMap['mtime'] == mtime) {
      return cachedMap['hash'] as String;
    }
    final hash = (await md5.bind(file.openRead()).first).toString();
    await hashes.write(_hashKey(name), {
      'hash': hash,
      'size': stat.size,
      'mtime': mtime,
    });
    return hash;
  }

  Future<void> _rememberRemoteHash(String name, String hash) async {
    final cached = hashes.read(_hashKey(name));
    if (cached is Map && cached['hash'] == hash) return;
    // * No size or time: the local file, if any, gets hashed again.
    await hashes.write(_hashKey(name), {'hash': hash});
  }

  Future<void> _rememberLocalHash(String name, File file, String hash) async {
    final stat = await file.stat();
    await hashes.write(_hashKey(name), {
      'hash': hash,
      'size': stat.size,
      'mtime': stat.modified.millisecondsSinceEpoch,
    });
  }

  // ── Clean-up ─────────────────────────────────────────────────────────────

  bool _due(String key, Duration interval, DateTime now) {
    final last = state.read(key);
    if (last is! int) return true;
    final since = now.difference(DateTime.fromMillisecondsSinceEpoch(last));
    // * A negative gap means the clock was set back: don't wait for it.
    return since.isNegative || since >= interval;
  }

  /// Removes tombstones, here and on the backend, once they have expired
  /// and every active device has synced since they were made.
  Future<void> _purgeTombstones(DateTime now) async {
    if (!_due(_lastPurgeKey, purgeInterval, now)) return;
    final devices = await backend.listDevices();
    final activeSince = now.subtract(deviceActiveWindow);
    final syncTimes = [
      for (final device in devices)
        if (device.lastSyncAt.isAfter(activeSince)) device.lastSyncAt,
    ];
    final everyoneSyncedBy = syncTimes.isEmpty
        ? now
        : syncTimes.reduce((a, b) => a.isBefore(b) ? a : b);

    final expired = [
      for (final id in expiredTombstoneIds(entries.all, now))
        if (entries.get(id)!.deletedAt!.isBefore(everyoneSyncedBy)) id,
    ];
    for (final id in expired) {
      await backend.deleteRecord(id);
      await state.write(_syncedKey(id), null);
    }
    if (expired.isNotEmpty) await entries.deleteAll(expired);
    await state.write(_lastPurgeKey, syncMillis(now));
  }

  /// Deletes backend media no entry uses any more. Skipped while any media
  /// file's hash is unknown, since that file might be one of them.
  Future<void> _cleanUpMedia(DateTime now) async {
    if (!_due(_lastMediaCleanupKey, mediaCleanupInterval, now)) return;
    final used = <String>{};
    for (final entry in entries.all) {
      for (final m in entryMedia(entry)) {
        final cached = hashes.read(_hashKey(m.name));
        if (cached is! Map) return;
        used.add(cached['hash'] as String);
      }
    }
    final cutoff = now.subtract(mediaGrace);
    for (final remote in await backend.listMedia()) {
      final created = remote.createdAt;
      if (used.contains(remote.hash) || created == null) continue;
      if (created.isBefore(cutoff)) await backend.deleteMedia(remote.hash);
    }
    await state.write(_lastMediaCleanupKey, syncMillis(now));
  }
}
