import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/journal_import.dart';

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
  });

  final List<SyncRecord> records;

  /// Pass to the next [SyncBackend.pull] to get only later changes.
  final String cursor;

  /// [records] is everything the backend holds, not only recent changes.
  final bool fullScan;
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

  Future<void> push(SyncRecord record);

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
