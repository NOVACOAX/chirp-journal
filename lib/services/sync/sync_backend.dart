import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/journal_import.dart';
import 'package:chirp_journal/services/vault/vault_key_record.dart';

/// The kind of a media file, which decides the folder it lives in.
enum SyncMediaKind { image, video, audio }

/// The media files [entry] lists, with their kind.
Iterable<({String name, SyncMediaKind kind})> entryMedia(
  JournalModel entry,
) sync* {
  for (final name in entry.images ?? const <String>[]) {
    yield (name: name, kind: SyncMediaKind.image);
  }
  for (final name in entry.videos ?? const <String>[]) {
    yield (name: name, kind: SyncMediaKind.video);
  }
  for (final name in entry.audio ?? const <String>[]) {
    yield (name: name, kind: SyncMediaKind.audio);
  }
}

/// Compares sync times at millisecond precision, the precision Hive keeps.
int syncMillis(DateTime time) => time.millisecondsSinceEpoch;

/// One entry as a backend stores it: the entry plus the content hash (MD5,
/// lowercase hex) of each media file it lists, so media is stored once per
/// content and fetched by hash.
class SyncRecord {
  SyncRecord(this.entry, [Map<String, String>? media]) : media = media ?? {};

  final JournalModel entry;

  /// File name to content hash. A name with no hash has no remote copy.
  final Map<String, String> media;

  static const formatVersion = 2;

  Map<String, dynamic> toJson() {
    // * `lastBackup` and `localChanges` describe this phone, not the entry.
    final json = entry.toJson()
      ..remove('lastBackup')
      ..remove('localChanges');
    return {'format': formatVersion, 'entry': json, 'media': media};
  }

  static SyncRecord? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final entry = chirpEntryFromJson(raw['entry']);
    if (entry == null) return null;
    final media = <String, String>{};
    final rawMedia = raw['media'];
    if (rawMedia is Map) {
      for (final item in rawMedia.entries) {
        if (item.key is String && item.value is String) {
          media[item.key as String] = item.value as String;
        }
      }
    }
    return SyncRecord(entry, media);
  }
}

/// The id of the record holding the let-go log: the times rants were let
/// go, and nothing else. Older app versions skip it, since it has no
/// `entry` ([SyncRecord.fromJson] returns null).
const letGoRecordId = 'stats-letgo';

/// The let-go record's payload.
Map<String, dynamic> letGoPayload(List<int> times, DateTime updatedAt) => {
  'format': SyncRecord.formatVersion,
  'kind': 'letgo',
  'times': times,
  'updatedAt': updatedAt.toUtc().toIso8601String(),
};

/// The times in a let-go payload, or null when [raw] is something else.
({List<int> times, DateTime? updatedAt})? letGoFromPayload(Object? raw) {
  if (raw is! Map || raw['kind'] != 'letgo') return null;
  final times = raw['times'];
  if (times is! List) return null;
  return (
    times: times.whereType<int>().toList(),
    updatedAt: DateTime.tryParse('${raw['updatedAt']}'),
  );
}

/// The id of the record holding the earned badges: badge id to the
/// earliest time it was earned. Built like the let-go record, so older app
/// versions skip it too.
const badgesRecordId = 'stats-badges';

/// The badges record's payload.
Map<String, dynamic> badgesPayload(
  Map<String, int> earned,
  DateTime updatedAt,
) => {
  'format': SyncRecord.formatVersion,
  'kind': 'badges',
  'earned': earned,
  'updatedAt': updatedAt.toUtc().toIso8601String(),
};

/// The badges in a badges payload, or null when [raw] is something else.
({Map<String, int> earned, DateTime? updatedAt})? badgesFromPayload(
  Object? raw,
) {
  if (raw is! Map || raw['kind'] != 'badges') return null;
  final earned = raw['earned'];
  if (earned is! Map) return null;
  return (
    earned: {
      for (final e in earned.entries)
        if (e.key is String && e.value is int) e.key as String: e.value as int,
    },
    updatedAt: DateTime.tryParse('${raw['updatedAt']}'),
  );
}

/// The id of the record holding the writer's people pages (personas):
/// persona id to its name, notes and times, plus `never:<name>` for names
/// Nib must not ask about. Built like the badges record, so older app
/// versions skip it too. Summaries aren't in it.
const peopleRecordId = 'stats-people';

/// One person's record: `name`, `notes`, `u` (updated, UTC ms), and
/// `deleted` or `never` when set.
typedef PeopleRecords = Map<String, Map<String, Object?>>;

/// The people record's payload.
Map<String, dynamic> peoplePayload(PeopleRecords people, DateTime updatedAt) =>
    {
      'format': SyncRecord.formatVersion,
      'kind': 'people',
      'people': people,
      'updatedAt': updatedAt.toUtc().toIso8601String(),
    };

/// The people in a people payload, or null when [raw] is something else.
({PeopleRecords people, DateTime? updatedAt})? peopleFromPayload(Object? raw) {
  if (raw is! Map || raw['kind'] != 'people') return null;
  final people = raw['people'];
  if (people is! Map) return null;
  return (
    people: {
      for (final e in people.entries)
        if (e.key is String && e.value is Map && (e.value as Map)['u'] is int)
          e.key as String: Map<String, Object?>.from(e.value as Map),
    },
    updatedAt: DateTime.tryParse('${raw['updatedAt']}'),
  );
}

/// [a] and [b] merged one person at a time: the later `u` wins; at the
/// same time a deletion wins.
PeopleRecords mergePeople(PeopleRecords a, PeopleRecords b) {
  final out = <String, Map<String, Object?>>{...a};
  for (final e in b.entries) {
    final mine = out[e.key];
    if (mine == null) {
      out[e.key] = e.value;
      continue;
    }
    final mu = mine['u'] as int, bu = e.value['u'] as int;
    if (bu > mu || (bu == mu && e.value['deleted'] == true)) {
      out[e.key] = e.value;
    }
  }
  return out;
}

/// The vault-key record's payload ([vaultKeyRecordId]): the record, plus
/// [pushedAt], the time the backend orders writes by. A server ignores a
/// write older than the one it holds, so [pushedAt] is later than any copy
/// seen, while the record's own `updatedAt` stays when the PIN changed.
/// Older app versions skip it, since it has no `entry`.
Map<String, dynamic> vaultKeyPayload(
  VaultKeyRecord record,
  DateTime pushedAt,
) => {...record.toJson(), 'pushedAt': pushedAt.toUtc().toIso8601String()};

/// The record in a vault-key payload, or null when [raw] is something else.
({VaultKeyRecord record, DateTime? pushedAt})? vaultKeyFromPayload(
  Object? raw,
) {
  final record = VaultKeyRecord.fromJson(raw);
  if (record == null) return null;
  return (
    record: record,
    pushedAt: DateTime.tryParse('${(raw as Map)['pushedAt']}'),
  );
}

/// A media file held by a backend.
class RemoteMedia {
  RemoteMedia(this.hash, this.createdAt);

  final String hash;
  final DateTime? createdAt;
}

/// A phone that syncs this journal, and when it last pulled every change.
class SyncDevice {
  SyncDevice({required this.id, required this.name, required this.lastSyncAt});

  final String id;
  final String name;
  final DateTime lastSyncAt;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'lastSyncAt': lastSyncAt.toUtc().toIso8601String(),
  };

  static SyncDevice? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'], name = raw['name'];
    final last = DateTime.tryParse('${raw['lastSyncAt']}');
    if (id is! String || last == null) return null;
    return SyncDevice(
      id: id,
      name: name is String ? name : '',
      lastSyncAt: last,
    );
  }
}

/// What [SyncBackend.pull] found.
class SyncPull {
  SyncPull({
    required this.records,
    required this.cursor,
    required this.fullScan,
    this.letGo,
    this.letGoUpdatedAt,
    this.badges,
    this.badgesUpdatedAt,
    this.people,
    this.peopleUpdatedAt,
    this.vaultKey,
    this.vaultKeyUpdatedAt,
  });

  final List<SyncRecord> records;

  /// Pass to the next [SyncBackend.pull] to get only later changes.
  final String cursor;

  /// [records] is everything the backend holds, not only recent changes.
  final bool fullScan;

  /// The let-go times the backend holds, or null when the let-go record
  /// isn't in this pull (unchanged, or there is none).
  final List<int>? letGo;

  /// When the let-go record was last written, if it is in this pull.
  final DateTime? letGoUpdatedAt;

  /// The earned badges the backend holds, or null when the badges record
  /// isn't in this pull (unchanged, or there is none).
  final Map<String, int>? badges;

  /// When the badges record was last written, if it is in this pull.
  final DateTime? badgesUpdatedAt;

  /// The people records the backend holds, or null when the people record
  /// isn't in this pull (unchanged, or there is none).
  final PeopleRecords? people;

  /// When the people record was last written, if it is in this pull.
  final DateTime? peopleUpdatedAt;

  /// The vault-key record the backend holds, or null when it isn't in this
  /// pull (unchanged, or there is none). With several copies, the one
  /// [pickVaultKey] keeps.
  final VaultKeyRecord? vaultKey;

  /// The latest `pushedAt` of the vault-key copies in this pull.
  final DateTime? vaultKeyUpdatedAt;
}

/// A media file that can't be transferred right now (missing on the
/// backend, corrupted download). Sync records it and carries on; any other
/// error stops the sync run.
class SyncFileException implements Exception {
  SyncFileException(this.reason, {this.permanent = false});

  final String reason;

  /// Trying again won't help (the file is gone), so sync stops asking.
  final bool permanent;

  @override
  String toString() => reason;
}

/// Where synced data lives: Google Drive now, the self-hosted server and
/// iCloud later. [SyncEngine] holds the merge rules; a backend only stores
/// and fetches.
abstract class SyncBackend {
  /// Entries stored in an older layout that still have to be merged, or
  /// none. Called at the start of every run.
  Future<List<SyncRecord>> readLegacy();

  /// Called once every record from [readLegacy] has been pushed in the
  /// current layout, so the old copy can go.
  Future<void> finishLegacy();

  /// Records changed since [cursor], or every record when [cursor] is null
  /// or no longer valid.
  Future<SyncPull> pull(String? cursor);

  /// Stores [record]. A private or vault record replaces the old one
  /// rather than updating it, where the backend keeps old revisions.
  Future<void> push(SyncRecord record);

  /// Stores the let-go log (record [letGoRecordId]), replacing the one
  /// there.
  Future<void> pushLetGo(List<int> times, DateTime updatedAt);

  /// Stores the earned badges (record [badgesRecordId]), replacing the ones
  /// there.
  Future<void> pushBadges(Map<String, int> earned, DateTime updatedAt);

  /// Stores the people records (record [peopleRecordId]), replacing the
  /// ones there.
  Future<void> pushPeople(PeopleRecords people, DateTime updatedAt);

  /// Stores the vault-key record [payload] ([vaultKeyPayload]), replacing
  /// the one there: on Drive the file is deleted and created again, so no
  /// revision keeps the old copy. [updatedAt] orders writes.
  Future<void> pushVaultKey(Map<String, dynamic> payload, DateTime updatedAt);

  /// Removes a record for good (expired tombstones only).
  Future<void> deleteRecord(String id);

  Future<bool> hasMedia(String hash);

  /// Uploads [file], which has content hash [hash]. [fileName] is the name
  /// the entry uses, for the media type.
  Future<void> uploadMedia(String hash, File file, {required String fileName});

  /// Downloads the media with [hash] to [target]. Never leaves a partial
  /// file at [target].
  Future<void> downloadMedia(String hash, File target);

  Future<List<RemoteMedia>> listMedia();

  Future<void> deleteMedia(String hash);

  Future<void> putDevice(SyncDevice device);

  Future<List<SyncDevice>> listDevices();

  /// Removes device [id]; nothing happens if there is none.
  Future<void> deleteDevice(String id);

  Future<void> close();
}
