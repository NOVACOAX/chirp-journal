import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/services/badges.dart' show mergeEarned;
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/sync/server_client.dart';
import 'package:chirp_journal/services/sync/sync_backend.dart';
import 'package:chirp_journal/services/vault/vault_key_record.dart';
import 'package:cryptography/cryptography.dart';

/// The server needs signing in again (the session ended or was revoked).
class ServerSignedOut implements Exception {
  @override
  String toString() => 'Sign in to your server again.';
}

/// Sync through a self-hosted Chirp Journal server. Everything is encrypted
/// on the phone first (see [JournalCipher]); the server only stores it.
class ServerSyncBackend implements SyncBackend {
  ServerSyncBackend(this.client, this.cipher, {required this.tempDir});

  final ServerClient client;
  final JournalCipher cipher;

  /// Where encrypted copies of media wait while they upload or download.
  final Directory tempDir;

  int _tempCount = 0;

  File _temp() => File(
    '${tempDir.path}/chirp_sync_${DateTime.now().microsecondsSinceEpoch}_'
    '${_tempCount++}',
  );

  Future<T> _call<T>(Future<T> Function() run) async {
    try {
      return await run();
    } on ServerException catch (e) {
      if (e.status == 401) throw ServerSignedOut();
      rethrow;
    }
  }

  @override
  Future<List<SyncRecord>> readLegacy() async => const [];

  @override
  Future<void> finishLegacy() async {}

  @override
  Future<SyncPull> pull(String? cursor) => _call(() async {
    var since = cursor;
    var fullScan = cursor == null;
    final records = <SyncRecord>[];
    final letGoId = cipher.recordId(letGoRecordId);
    Set<int>? letGo;
    DateTime? letGoAt;
    final badgesId = cipher.recordId(badgesRecordId);
    Map<String, int>? badges;
    DateTime? badgesAt;
    final peopleId = cipher.recordId(peopleRecordId);
    PeopleRecords? people;
    DateTime? peopleAt;
    final vaultKeyId = cipher.recordId(vaultKeyRecordId);
    VaultKeyRecord? vaultKey;
    DateTime? vaultKeyAt;
    while (true) {
      final ({List<Map<String, dynamic>> records, String cursor, bool more})
      page;
      try {
        page = await client.records(since);
      } on ServerException catch (e) {
        // * The server was reset or restored: read everything.
        if (e.status != 410 || since == null) rethrow;
        since = null;
        fullScan = true;
        records.clear();
        letGo = null;
        letGoAt = null;
        badges = null;
        badgesAt = null;
        people = null;
        peopleAt = null;
        vaultKey = null;
        vaultKeyAt = null;
        continue;
      }
      for (final raw in page.records) {
        final payload = await _open(raw);
        if (raw['id'] == letGoId) {
          // * Only under its own id, so an entry can't pose as it.
          final read = letGoFromPayload(payload);
          if (read == null) continue;
          (letGo ??= {}).addAll(read.times);
          letGoAt = read.updatedAt ?? letGoAt;
          continue;
        }
        if (raw['id'] == vaultKeyId) {
          final read = vaultKeyFromPayload(payload);
          if (read == null) continue;
          vaultKey = pickVaultKey(vaultKey, read.record);
          vaultKeyAt = read.pushedAt ?? vaultKeyAt;
          continue;
        }
        if (raw['id'] == badgesId) {
          // * Only under its own id, as the let-go record.
          final read = badgesFromPayload(payload);
          if (read == null) continue;
          badges = mergeEarned(badges ?? const {}, read.earned);
          badgesAt = read.updatedAt ?? badgesAt;
          continue;
        }
        if (raw['id'] == peopleId) {
          // * Only under its own id, as the badges record.
          final read = peopleFromPayload(payload);
          if (read == null) continue;
          people = mergePeople(people ?? const {}, read.people);
          peopleAt = read.updatedAt ?? peopleAt;
          continue;
        }
        final record = SyncRecord.fromJson(payload);
        // * Its id must be the one the server filed it under.
        final id = record?.entry.id;
        if (id == null || cipher.recordId(id) != raw['id']) continue;
        records.add(record!);
      }
      since = page.cursor;
      if (!page.more) break;
    }
    return SyncPull(
      records: records,
      cursor: since,
      fullScan: fullScan,
      letGo: letGo?.toList(),
      letGoUpdatedAt: letGoAt,
      badges: badges,
      badgesUpdatedAt: badgesAt,
      people: people,
      peopleUpdatedAt: peopleAt,
      vaultKey: vaultKey,
      vaultKeyUpdatedAt: vaultKeyAt,
    );
  });

  /// The decrypted JSON of record [raw], or null when it isn't ours.
  Future<Object?> _open(Map<String, dynamic> raw) async {
    try {
      final plain = await cipher.openRecord(
        raw['id'] as String,
        raw['data'] as String,
      );
      return jsonDecode(utf8.decode(plain));
    } on SecretBoxAuthenticationError {
      return null; // * Not ours, or altered: ignore it.
    } on FormatException {
      return null;
    }
  }

  @override
  Future<void> push(SyncRecord record) => _call(() async {
    final serverId = cipher.recordId(record.entry.id!);
    final data = await cipher.sealRecord(
      serverId,
      utf8.encode(jsonEncode(record.toJson())),
    );
    await client.putRecord(
      serverId,
      syncMillis(record.entry.updatedAt),
      data,
      locked: record.entry.privacyLevel > 0 || record.entry.sealed != null,
    );
  });

  /// Sent locked, so API keys never see it.
  @override
  Future<void> pushLetGo(List<int> times, DateTime updatedAt) =>
      _call(() async {
        final serverId = cipher.recordId(letGoRecordId);
        final data = await cipher.sealRecord(
          serverId,
          utf8.encode(jsonEncode(letGoPayload(times, updatedAt))),
        );
        await client.putRecord(
          serverId,
          syncMillis(updatedAt),
          data,
          locked: true,
        );
      });

  /// Sent locked, so API keys never see it.
  /// Locked, like every vault record: API keys without
  /// `records:read-locked` never see it.
  @override
  Future<void> pushVaultKey(Map<String, dynamic> payload, DateTime updatedAt) =>
      _call(() async {
        final serverId = cipher.recordId(vaultKeyRecordId);
        final data = await cipher.sealRecord(
          serverId,
          utf8.encode(jsonEncode(payload)),
        );
        await client.putRecord(
          serverId,
          syncMillis(updatedAt),
          data,
          locked: true,
        );
      });

  @override
  Future<void> pushPeople(PeopleRecords people, DateTime updatedAt) =>
      _call(() async {
        final serverId = cipher.recordId(peopleRecordId);
        final data = await cipher.sealRecord(
          serverId,
          utf8.encode(jsonEncode(peoplePayload(people, updatedAt))),
        );
        await client.putRecord(
          serverId,
          syncMillis(updatedAt),
          data,
          locked: true,
        );
      });

  @override
  Future<void> pushBadges(Map<String, int> earned, DateTime updatedAt) =>
      _call(() async {
        final serverId = cipher.recordId(badgesRecordId);
        final data = await cipher.sealRecord(
          serverId,
          utf8.encode(jsonEncode(badgesPayload(earned, updatedAt))),
        );
        await client.putRecord(
          serverId,
          syncMillis(updatedAt),
          data,
          locked: true,
        );
      });

  @override
  Future<void> deleteRecord(String id) =>
      _call(() => client.deleteRecord(cipher.recordId(id)));

  @override
  Future<bool> hasMedia(String hash) =>
      _call(() => client.hasMedia(cipher.mediaId(hash)));

  @override
  Future<void> uploadMedia(
    String hash,
    File file, {
    required String fileName,
  }) => _call(() async {
    await tempDir.create(recursive: true);
    final sealed = _temp();
    try {
      await cipher.encryptFile(file, sealed);
      await client.putMedia(
        cipher.mediaId(hash),
        sealed,
        await cipher.sealText(hash),
      );
    } on ServerException catch (e) {
      if (e.status == 413) {
        throw SyncFileException('Too large for your server.');
      }
      if (e.status == 401) rethrow;
      if (e.status >= 400 && e.status < 500) {
        throw SyncFileException(e.message);
      }
      rethrow;
    } finally {
      if (await sealed.exists()) await sealed.delete();
    }
  });

  @override
  Future<void> downloadMedia(String hash, File target) => _call(() async {
    await tempDir.create(recursive: true);
    final sealed = _temp();
    final partial = File('${target.path}.partial');
    try {
      await client.getMedia(cipher.mediaId(hash), sealed);
      await target.parent.create(recursive: true);
      await cipher.decryptFile(sealed, partial);
      await partial.rename(target.path);
    } on ServerException catch (e) {
      if (e.status == 404) {
        throw SyncFileException(
          'Not on your server any more.',
          permanent: true,
        );
      }
      if (e.code == 'incomplete') throw SyncFileException(e.message);
      rethrow;
    } on SecretBoxAuthenticationError {
      throw SyncFileException('The download was corrupted.');
    } on FormatException {
      throw SyncFileException('The download was corrupted.');
    } finally {
      if (await sealed.exists()) await sealed.delete();
      if (await partial.exists()) await partial.delete();
    }
  });

  @override
  Future<List<RemoteMedia>> listMedia() => _call(() async {
    final media = <RemoteMedia>[];
    for (final raw in await client.listMedia()) {
      try {
        final hash = await cipher.openText(raw['meta'] as String);
        // * Only trust a hash that matches the id it was filed under.
        if (cipher.mediaId(hash) != raw['id']) continue;
        media.add(RemoteMedia(hash, DateTime.tryParse('${raw['createdAt']}')));
      } on SecretBoxAuthenticationError {
        continue;
      } on FormatException {
        continue;
      }
    }
    return media;
  });

  @override
  Future<void> deleteMedia(String hash) =>
      _call(() => client.deleteMedia(cipher.mediaId(hash)));

  @override
  Future<void> putDevice(SyncDevice device) =>
      _call(() => client.putDevice(device.id, device.name, device.lastSyncAt));

  @override
  Future<void> deleteDevice(String id) => _call(() => client.deleteDevice(id));

  @override
  Future<List<SyncDevice>> listDevices() => _call(
    () async => [
      for (final raw in await client.devices())
        if (SyncDevice.fromJson(raw) case final device?) device,
    ],
  );

  @override
  Future<void> close() async => client.close();
}
