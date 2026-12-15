import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/services/badges.dart' show mergeEarned;
import 'package:chirp_journal/services/drive_client.dart';
import 'package:chirp_journal/services/journal_import.dart';
import 'package:chirp_journal/services/sync/sync_backend.dart';
import 'package:chirp_journal/services/vault/vault_key_record.dart';

/// Sync through the app's hidden Google Drive folder (`appDataFolder`):
///
/// - `entry-<id>.json`: one [SyncRecord] per entry
/// - `entry-stats-letgo.json`: the let-go log ([letGoRecordId]), named like
///   an entry so it travels the same way; older versions skip it
/// - `entry-stats-badges.json`: the earned badges ([badgesRecordId]), kept
///   the same way
/// - `entry-vault-key.json`: the vault key wrapped with the PIN and the
///   recovery code ([vaultKeyRecordId]), skipped by older versions too
/// - `media-<md5>`: one file per media content
/// - `device-<id>.json`: one [SyncDevice] per phone
/// - `owner.json`: the Chirp account the folder belongs to ([claim])
///
/// Backups made before sync (version 2.2 and older) are one
/// `journal_entries_backup.json` plus media files named as on the phone.
/// [readLegacy] reads that JSON and renames the media to `media-<md5>` on
/// Drive, with no download or upload. A phone still on 2.2 can write the old
/// backup again; it is then merged again.
///
/// Private and vault records, and the vault-key record, are deleted and
/// created again rather than updated, so Drive's revision history never
/// keeps an older copy (the plain text of an entry moved into the vault).
///
/// The folder belongs to the Google account, not to the Chirp account, so
/// [claim] must succeed before syncing: otherwise two Chirp accounts using
/// the same Google account would merge their journals.
class DriveSyncBackend implements SyncBackend {
  DriveSyncBackend(this.drive, {this.readConcurrency = 8});

  final DriveClient drive;
  final int readConcurrency;

  static const legacyJsonName = 'journal_entries_backup.json';
  static const ownerName = 'owner.json';
  static const _entryPrefix = 'entry-';
  static const _mediaPrefix = 'media-';
  static const _devicePrefix = 'device-';

  static String entryName(String id) => '$_entryPrefix$id.json';
  static String mediaName(String hash) => '$_mediaPrefix$hash';
  static String deviceName(String id) => '$_devicePrefix$id.json';

  static bool isSyncFile(String name) =>
      name.startsWith(_entryPrefix) ||
      name.startsWith(_mediaPrefix) ||
      name.startsWith(_devicePrefix) ||
      name == ownerName;

  /// Drive file id per entry id, learned while pulling, so pushes update in
  /// place without a lookup.
  final _entryFileIds = <String, String>{};
  final _mediaKnown = <String, bool>{};
  final _deviceFileIds = <String, String>{};

  /// What [readLegacy] found, for [finishLegacy] to remove.
  final _legacyFileIds = <String>[];

  // ── Owner ────────────────────────────────────────────────────────────────

  /// Makes sure the folder is the journal of the Chirp account [uid]. A
  /// folder with no owner (empty, or synced before owners were recorded) is
  /// claimed for [uid]. Throws [DriveOwnedByOther] if another account owns
  /// it; nothing is written then.
  Future<void> claim(String uid) async {
    for (final file in await drive.findAppDataFiles(ownerName)) {
      final owner = _ownerOf(await drive.readBytes(file.id));
      if (owner == null) continue; // * Damaged: rewritten below.
      if (owner == uid) return;
      throw DriveOwnedByOther();
    }
    await drive.writeBytes(
      name: ownerName,
      bytes: utf8.encode(jsonEncode({'uid': uid})),
      mimeType: 'application/json',
    );
  }

  static String? _ownerOf(List<int> bytes) {
    try {
      final json = jsonDecode(utf8.decode(bytes));
      final uid = json is Map ? json['uid'] : null;
      return uid is String && uid.isNotEmpty ? uid : null;
    } on FormatException {
      return null;
    }
  }

  // ── Legacy backups ───────────────────────────────────────────────────────

  @override
  Future<List<SyncRecord>> readLegacy() async {
    _legacyFileIds.clear();
    final jsons = await drive.findAppDataFiles(legacyJsonName);
    if (jsons.isEmpty) return const [];

    final records = <SyncRecord>[];
    for (final json in jsons) {
      final decoded = jsonDecode(utf8.decode(await drive.readBytes(json.id)));
      if (decoded is! List) continue;
      for (final raw in decoded) {
        final entry = chirpEntryFromJson(raw);
        if (entry != null) records.add(SyncRecord(entry));
      }
    }

    // * Old media sits under the name the phone uses. Give each the
    // * content-hash name Drive already knows (its md5Checksum).
    final wanted = {
      for (final record in records)
        for (final m in entryMedia(record.entry)) m.name,
    };
    final byName = <String, DriveFile>{};
    final hashes = <String>{};
    final legacyMedia = <DriveFile>[];
    for (final file in await drive.listAppDataFiles()) {
      if (file.name.startsWith(_mediaPrefix)) {
        hashes.add(file.name.substring(_mediaPrefix.length));
      } else if (!isSyncFile(file.name) && file.name != legacyJsonName) {
        legacyMedia.add(file);
      }
    }
    for (final file in legacyMedia) {
      final hash = file.md5Checksum;
      if (hash == null || !wanted.contains(file.name)) {
        _legacyFileIds.add(file.id);
        continue;
      }
      byName[file.name] = file;
      if (hashes.add(hash)) {
        await drive.renameFile(file.id, mediaName(hash));
      } else {
        _legacyFileIds.add(file.id); // * Same content already stored.
      }
      _mediaKnown[hash] = true;
    }
    for (final record in records) {
      for (final m in entryMedia(record.entry)) {
        final hash = byName[m.name]?.md5Checksum;
        if (hash != null) record.media[m.name] = hash;
      }
    }

    _legacyFileIds.addAll(jsons.map((json) => json.id));
    return records;
  }

  @override
  Future<void> finishLegacy() async {
    for (final id in _legacyFileIds) {
      await drive.deleteFile(id);
    }
    _legacyFileIds.clear();
  }

  // ── Entries ──────────────────────────────────────────────────────────────

  @override
  Future<SyncPull> pull(String? cursor) async {
    if (cursor != null) {
      try {
        final feed = await drive.listChanges(cursor);
        final files = [
          for (final change in feed.changes)
            if (!change.removed &&
                change.file != null &&
                change.file!.name.startsWith(_entryPrefix))
              change.file!,
        ];
        return _pulled(files, cursor: feed.nextToken, fullScan: false);
      } on DriveHttpException catch (e) {
        // * The token expired: read everything instead.
        if (e.statusCode != 404 && e.statusCode != 410) rethrow;
      }
    }

    // * Take the token first, so changes made while listing come next time.
    final token = await drive.startPageToken();
    final files = [
      for (final file in await drive.listAppDataFiles())
        if (file.name.startsWith(_entryPrefix)) file,
    ];
    return _pulled(files, cursor: token, fullScan: true);
  }

  Future<SyncPull> _pulled(
    List<DriveFile> files, {
    required String cursor,
    required bool fullScan,
  }) async {
    final letGoName = entryName(letGoRecordId);
    final letGo = await _readLetGo([
      for (final file in files)
        if (file.name == letGoName) file,
    ]);
    final badgesName = entryName(badgesRecordId);
    final badges = await _readBadges([
      for (final file in files)
        if (file.name == badgesName) file,
    ]);
    final peopleName = entryName(peopleRecordId);
    final people = await _readPeople([
      for (final file in files)
        if (file.name == peopleName) file,
    ]);
    final vaultKeyName = entryName(vaultKeyRecordId);
    final vaultKey = await _readVaultKey([
      for (final file in files)
        if (file.name == vaultKeyName) file,
    ]);
    final records = await _readEntries([
      for (final file in files)
        if (file.name != letGoName &&
            file.name != badgesName &&
            file.name != peopleName &&
            file.name != vaultKeyName)
          file,
    ], removeDuplicates: fullScan);
    return SyncPull(
      records: records,
      cursor: cursor,
      fullScan: fullScan,
      letGo: letGo?.times,
      letGoUpdatedAt: letGo?.updatedAt,
      badges: badges?.earned,
      badgesUpdatedAt: badges?.updatedAt,
      people: people?.people,
      peopleUpdatedAt: people?.updatedAt,
      vaultKey: vaultKey?.record,
      vaultKeyUpdatedAt: vaultKey?.pushedAt,
    );
  }

  /// The vault-key record [pickVaultKey] keeps among every copy of its
  /// file, or null when there is none. Two phones can write it at once;
  /// the next push replaces every copy.
  Future<({VaultKeyRecord record, DateTime? pushedAt})?> _readVaultKey(
    List<DriveFile> files,
  ) async {
    VaultKeyRecord? kept;
    DateTime? newest;
    for (final file in files) {
      final List<int> bytes;
      try {
        bytes = await drive.readBytes(file.id);
      } on DriveHttpException catch (e) {
        if (e.statusCode == 404) continue; // * Deleted since listing.
        rethrow;
      }
      final ({VaultKeyRecord record, DateTime? pushedAt})? read;
      try {
        read = vaultKeyFromPayload(jsonDecode(utf8.decode(bytes)));
      } on FormatException {
        continue; // * Cut short: skip it.
      }
      if (read == null) continue;
      kept = pickVaultKey(kept, read.record);
      final at = read.pushedAt;
      if (at != null && (newest == null || at.isAfter(newest))) newest = at;
    }
    if (kept == null) return null;
    return (record: kept, pushedAt: newest);
  }

  /// The times in every copy of the let-go file, or null when there is
  /// none. Two phones can create it at once; every copy is kept, since the
  /// times are merged and a copy only grows, and pushes go to the newest.
  Future<({List<int> times, DateTime? updatedAt})?> _readLetGo(
    List<DriveFile> files,
  ) async {
    final times = <int>{};
    DateTime? newest;
    String? newestId;
    for (final file in files) {
      final List<int> bytes;
      try {
        bytes = await drive.readBytes(file.id);
      } on DriveHttpException catch (e) {
        if (e.statusCode == 404) continue; // * Deleted since listing.
        rethrow;
      }
      final ({List<int> times, DateTime? updatedAt})? read;
      try {
        read = letGoFromPayload(jsonDecode(utf8.decode(bytes)));
      } on FormatException {
        continue; // * Cut short: skip it.
      }
      if (read == null) continue;
      times.addAll(read.times);
      final at = read.updatedAt;
      if (newestId == null ||
          (at != null && (newest == null || at.isAfter(newest)))) {
        newest = at;
        newestId = file.id;
      }
    }
    if (newestId == null) return null;
    _entryFileIds[letGoRecordId] = newestId;
    return (times: times.toList(), updatedAt: newest);
  }

  /// The badges in every copy of the badges file, earliest time for each,
  /// or null when there is none. Copies are kept as for the let-go file.
  Future<({Map<String, int> earned, DateTime? updatedAt})?> _readBadges(
    List<DriveFile> files,
  ) async {
    var earned = <String, int>{};
    DateTime? newest;
    String? newestId;
    for (final file in files) {
      final List<int> bytes;
      try {
        bytes = await drive.readBytes(file.id);
      } on DriveHttpException catch (e) {
        if (e.statusCode == 404) continue; // * Deleted since listing.
        rethrow;
      }
      final ({Map<String, int> earned, DateTime? updatedAt})? read;
      try {
        read = badgesFromPayload(jsonDecode(utf8.decode(bytes)));
      } on FormatException {
        continue; // * Cut short: skip it.
      }
      if (read == null) continue;
      earned = mergeEarned(earned, read.earned);
      final at = read.updatedAt;
      if (newestId == null ||
          (at != null && (newest == null || at.isAfter(newest)))) {
        newest = at;
        newestId = file.id;
      }
    }
    if (newestId == null) return null;
    _entryFileIds[badgesRecordId] = newestId;
    return (earned: earned, updatedAt: newest);
  }

  /// The people in every copy of the people file, merged person by
  /// person, or null when there is none. Copies are kept as for badges.
  Future<({PeopleRecords people, DateTime? updatedAt})?> _readPeople(
    List<DriveFile> files,
  ) async {
    PeopleRecords people = {};
    DateTime? newest;
    String? newestId;
    for (final file in files) {
      final List<int> bytes;
      try {
        bytes = await drive.readBytes(file.id);
      } on DriveHttpException catch (e) {
        if (e.statusCode == 404) continue; // * Deleted since listing.
        rethrow;
      }
      final ({PeopleRecords people, DateTime? updatedAt})? read;
      try {
        read = peopleFromPayload(jsonDecode(utf8.decode(bytes)));
      } on FormatException {
        continue; // * Cut short: skip it.
      }
      if (read == null) continue;
      people = mergePeople(people, read.people);
      final at = read.updatedAt;
      if (newestId == null ||
          (at != null && (newest == null || at.isAfter(newest)))) {
        newest = at;
        newestId = file.id;
      }
    }
    if (newestId == null) return null;
    _entryFileIds[peopleRecordId] = newestId;
    return (people: people, updatedAt: newest);
  }

  Future<List<SyncRecord>> _readEntries(
    List<DriveFile> files, {
    bool removeDuplicates = false,
  }) async {
    final read = <({DriveFile file, SyncRecord record})>[];
    for (var i = 0; i < files.length; i += readConcurrency) {
      final batch = files.skip(i).take(readConcurrency);
      final results = await Future.wait(batch.map(_readEntry));
      read.addAll(results.whereType<({DriveFile file, SyncRecord record})>());
    }

    // * Two phones can create the same entry's file at once. Keep the
    // * newest copy's file; a full scan removes the others.
    final keep = <String, ({DriveFile file, SyncRecord record})>{};
    final extra = <DriveFile>[];
    for (final item in read) {
      final id = item.record.entry.id!;
      final seen = keep[id];
      if (seen == null ||
          syncMillis(item.record.entry.updatedAt) >
              syncMillis(seen.record.entry.updatedAt)) {
        if (seen != null) extra.add(seen.file);
        keep[id] = item;
      } else {
        extra.add(item.file);
      }
    }
    for (final item in keep.entries) {
      _entryFileIds[item.key] = item.value.file.id;
    }
    if (removeDuplicates) {
      for (final file in extra) {
        await drive.deleteFile(file.id);
      }
    }
    return [for (final item in read) item.record];
  }

  Future<({DriveFile file, SyncRecord record})?> _readEntry(
    DriveFile file,
  ) async {
    try {
      final bytes = await drive.readBytes(file.id);
      final record = SyncRecord.fromJson(jsonDecode(utf8.decode(bytes)));
      if (record == null) return null;
      return (file: file, record: record);
    } on DriveHttpException catch (e) {
      if (e.statusCode == 404) return null; // * Deleted since listing.
      rethrow;
    } on FormatException {
      return null; // * Not ours, or cut short: skip it.
    }
  }

  @override
  Future<void> push(SyncRecord record) {
    final entry = record.entry;
    final bytes = utf8.encode(jsonEncode(record.toJson()));
    // * Private, waiting or in the vault: no revision may keep the plain
    // * copy an earlier push left.
    if (entry.privacyLevel > 0 || entry.sealed != null) {
      return _replace(entry.id!, bytes);
    }
    return _write(entry.id!, bytes);
  }

  @override
  Future<void> pushVaultKey(Map<String, dynamic> payload, DateTime updatedAt) =>
      _replace(vaultKeyRecordId, utf8.encode(jsonEncode(payload)));

  /// Creates a new file for record [id], then deletes every older one.
  Future<void> _replace(String id, List<int> bytes) async {
    final name = entryName(id);
    final old = {...await drive.findAppDataFileIds(name), ?_entryFileIds[id]};
    final created = await drive.writeBytes(
      name: name,
      bytes: bytes,
      mimeType: 'application/json',
    );
    _entryFileIds[id] = created;
    for (final fileId in old) {
      if (fileId != created) await drive.deleteFile(fileId);
    }
  }

  @override
  Future<void> pushLetGo(List<int> times, DateTime updatedAt) => _write(
    letGoRecordId,
    utf8.encode(jsonEncode(letGoPayload(times, updatedAt))),
  );

  @override
  Future<void> pushBadges(Map<String, int> earned, DateTime updatedAt) =>
      _write(
        badgesRecordId,
        utf8.encode(jsonEncode(badgesPayload(earned, updatedAt))),
      );

  @override
  Future<void> pushPeople(PeopleRecords people, DateTime updatedAt) => _write(
    peopleRecordId,
    utf8.encode(jsonEncode(peoplePayload(people, updatedAt))),
  );

  /// Writes the file of record [id], in place when it exists.
  Future<void> _write(String id, List<int> bytes) async {
    final name = entryName(id);
    var existing = _entryFileIds[id];
    if (existing == null) {
      final ids = await drive.findAppDataFileIds(name);
      existing = ids.isEmpty ? null : ids.first;
    }
    try {
      _entryFileIds[id] = await drive.writeBytes(
        name: name,
        bytes: bytes,
        mimeType: 'application/json',
        existingId: existing,
      );
    } on DriveHttpException catch (e) {
      // * Deleted since we learned its id: create it again.
      if (e.statusCode != 404 || existing == null) rethrow;
      _entryFileIds[id] = await drive.writeBytes(
        name: name,
        bytes: bytes,
        mimeType: 'application/json',
      );
    }
  }

  @override
  Future<void> deleteRecord(String id) async {
    for (final fileId in await drive.findAppDataFileIds(entryName(id))) {
      await drive.deleteFile(fileId);
    }
    _entryFileIds.remove(id);
  }

  // ── Media ────────────────────────────────────────────────────────────────

  @override
  Future<bool> hasMedia(String hash) async => _mediaKnown[hash] ??=
      (await drive.findAppDataFileIds(mediaName(hash))).isNotEmpty;

  @override
  Future<void> uploadMedia(
    String hash,
    File file, {
    required String fileName,
  }) async {
    try {
      await drive.uploadFile(
        file: file,
        name: mediaName(hash),
        mimeType: 'application/octet-stream',
        replaceExisting: false,
      );
      _mediaKnown[hash] = true;
    } on DriveHttpException catch (e) {
      // * 403 is usually a full Drive. Other files may still fit.
      if (e.statusCode == 401) rethrow;
      if (e.statusCode >= 400 && e.statusCode < 500) {
        throw SyncFileException(describeDriveError(e));
      }
      rethrow;
    }
  }

  @override
  Future<void> downloadMedia(String hash, File target) async {
    final files = await drive.findAppDataFiles(mediaName(hash));
    if (files.isEmpty) {
      throw SyncFileException('Not on Drive any more.', permanent: true);
    }
    await target.parent.create(recursive: true);
    try {
      await drive.downloadFile(files.first, target);
    } on DriveIntegrityException catch (e) {
      throw SyncFileException(describeDriveError(e));
    }
  }

  @override
  Future<List<RemoteMedia>> listMedia() async => [
    for (final file in await drive.listAppDataFiles())
      if (file.name.startsWith(_mediaPrefix))
        RemoteMedia(file.name.substring(_mediaPrefix.length), file.createdTime),
  ];

  @override
  Future<void> deleteMedia(String hash) async {
    for (final id in await drive.findAppDataFileIds(mediaName(hash))) {
      await drive.deleteFile(id);
    }
    _mediaKnown.remove(hash);
  }

  // ── Devices ──────────────────────────────────────────────────────────────

  @override
  Future<void> putDevice(SyncDevice device) async {
    final name = deviceName(device.id);
    var existing = _deviceFileIds[device.id];
    if (existing == null) {
      final ids = await drive.findAppDataFileIds(name);
      existing = ids.isEmpty ? null : ids.first;
    }
    _deviceFileIds[device.id] = await drive.writeBytes(
      name: name,
      bytes: utf8.encode(jsonEncode(device.toJson())),
      mimeType: 'application/json',
      existingId: existing,
    );
  }

  @override
  Future<List<SyncDevice>> listDevices() async {
    final devices = <SyncDevice>[];
    for (final file in await drive.listAppDataFiles()) {
      if (!file.name.startsWith(_devicePrefix)) continue;
      try {
        final device = SyncDevice.fromJson(
          jsonDecode(utf8.decode(await drive.readBytes(file.id))),
        );
        if (device != null) devices.add(device);
      } on FormatException {
        continue;
      }
    }
    return devices;
  }

  @override
  Future<void> deleteDevice(String id) async {
    for (final fileId in await drive.findAppDataFileIds(deviceName(id))) {
      await drive.deleteFile(fileId);
    }
    _deviceFileIds.remove(id);
  }

  @override
  Future<void> close() async => drive.close();
}

/// The Drive folder holds another Chirp account's journal.
class DriveOwnedByOther implements Exception {
  @override
  String toString() =>
      "This Google account's Drive already holds another Chirp account's "
      'journal. Sync with a different Google account.';
}
