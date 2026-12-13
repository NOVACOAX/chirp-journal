import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:path/path.dart' as p;

/// Result of reading a journal export archive.
class JournalZipImportResult {
  JournalZipImportResult({
    required this.entries,
    required this.mediaPaths,
    required this.skippedEntries,
    this.letGo = const [],
    this.badges = const {},
  });

  final List<JournalModel> entries;

  /// Absolute paths of media files written to the app directory.
  final List<String> mediaPaths;

  /// Entries that could not be parsed and were left out.
  final int skippedEntries;

  /// Let-go times (UTC milliseconds) in the export.
  final List<int> letGo;

  /// Earned badges in the export: id to the time earned (UTC milliseconds).
  final Map<String, int> badges;
}

/// The file in a Chirp export holding the let-go log, next to
/// `journal_entries.json`, which stays a plain list so older versions can
/// still import the export (they skip this file).
const letGoExportName = 'let_go.json';

/// The contents of [letGoExportName]: `{"letGo": [...]}`.
String letGoExportJson(Iterable<int> times) =>
    jsonEncode({'letGo': times.toList()..sort()});

/// The file in a Chirp export holding the earned badges. Its own file for
/// the same reason as [letGoExportName].
const badgesExportName = 'badges.json';

/// The contents of [badgesExportName]: `{"badges": {"<id>": <ms>, ...}}`,
/// ids in order so the file is the same every time.
String badgesExportJson(Map<String, int> earned) => jsonEncode({
  'badges': {for (final id in earned.keys.toList()..sort()) id: earned[id]},
});

/// Matches thumbnails cached next to the originals: current
/// `<name>_512_resized.jpg` (plus its `.partial` while being written) and
/// legacy `<name>_150_resized.png`. They are derived data and never exported,
/// imported or backed up.
final RegExp resizedThumbnailPattern = RegExp(
  r'_\d+_resized\.(png|jpg)(\.partial)?$',
);

bool isDerivedThumbnail(String path) => resizedThumbnailPattern.hasMatch(path);

/// Joins [relative] onto [root] and returns null when the result would escape
/// [root] (zip-slip: entries such as `media/../../shared_prefs/x.xml`).
String? safeJoin(String root, String relative) {
  final normalizedRoot = p.normalize(p.absolute(root));
  final target = p.normalize(p.join(normalizedRoot, relative));
  if (!p.isWithin(normalizedRoot, target)) return null;
  return target;
}

double? _toDouble(Object? value) => value is num ? value.toDouble() : null;

DateTime? _toDateTime(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;

List<String> _toStringList(Object? value) =>
    value is List ? value.whereType<String>().toList() : <String>[];

/// Parses one entry of a Chirp Journal `journal_entries.json` export.
///
/// Tolerates the shapes older exports and hand-edited files produce:
/// whole-number coordinates, missing lists and missing timestamps. Returns
/// null when the entry has no id, since the id is the Hive key.
JournalModel? chirpEntryFromJson(Object? raw, {DateTime? fallbackTimestamp}) {
  if (raw is! Map) return null;
  final json = Map<String, dynamic>.from(raw);
  final id = json['id'];
  if (id is! String || id.isEmpty) return null;

  return JournalModel(
    id: id,
    json: json['json'] is String ? json['json'] as String : null,
    images: _toStringList(json['images']),
    videos: _toStringList(json['videos']),
    audio: _toStringList(json['audio']),
    labels: _toStringList(json['labels']),
    latitude: _toDouble(json['latitude']),
    longitude: _toDouble(json['longitude']),
    address: json['address'] is String ? json['address'] as String : null,
    timestamp:
        _toDateTime(json['timestamp']) ??
        _toDateTime(json['lastBackup']) ??
        fallbackTimestamp ??
        DateTime.now(),
    lastBackup: _toDateTime(json['lastBackup']),
    favorite: json['favorite'] == true,
    localChanges: json['localChanges'] is bool
        ? json['localChanges'] as bool
        : null,
    updatedAt: _toDateTime(json['updatedAt']),
    deletedAt: _toDateTime(json['deletedAt']),
    mood: json['mood'] is int ? json['mood'] as int : null,
    pinned: json['pinned'] == true,
    backgroundId: json['backgroundId'] is String
        ? json['backgroundId'] as String
        : null,
    promptId: json['promptId'] is String ? json['promptId'] as String : null,
    privacyLevel: json['privacyLevel'] is int ? json['privacyLevel'] as int : 0,
    feelings: _toStringList(json['feelings']),
    kind: json['kind'] is String ? json['kind'] as String : null,
    people: _toStringList(json['people']),
    sealed: json['sealed'] is String ? json['sealed'] as String : null,
    updateDays: json['updateDays'] is List
        ? (json['updateDays'] as List).whereType<int>().toList()
        : const <int>[],
  );
}

/// What a ZIP import keeps of [e]: nothing for a vault stub (a backup holds
/// no vault key, and a stub from another phone's vault can't be opened);
/// a vault or private entry comes back waiting for the vault, so it is
/// hidden at once and sealed at the next unlock.
JournalModel? entryForZipImport(JournalModel e) {
  if (e.sealed != null) return null;
  if (e.privacyLevel > 0) e.privacyLevel = 1;
  return e;
}

/// Converts Day One rich text (or plain text) to the Quill delta JSON string
/// this app stores. Supplied by the caller so this file stays free of the
/// Flutter-dependent helpers in `AppFunctions`.
typedef DayOneTextConverter = String Function(String dayOneText);

/// Parses one Day One `Journal.json` entry.
JournalModel? dayOneEntryFromJson(
  Object? raw,
  DayOneTextConverter convertText,
) {
  if (raw is! Map) return null;
  final entry = Map<String, dynamic>.from(raw);
  final id = entry['uuid'];
  if (id is! String || id.isEmpty) return null;

  List<String> mediaNames(Object? list, String extKey) => list is List
      ? list
            .whereType<Map>()
            .where((m) => m['md5'] != null && m[extKey] != null)
            .map((m) => '${m['md5']}.${m[extKey]}')
            .toList()
      : <String>[];

  final location = entry['location'] is Map ? entry['location'] as Map : null;
  final text = entry['richText'] ?? entry['text'] ?? '';

  return JournalModel(
    id: id,
    json: convertText(text is String ? text : ''),
    images: mediaNames(entry['photos'], 'type'),
    videos: mediaNames(entry['videos'], 'type'),
    audio: mediaNames(entry['audios'], 'format'),
    labels: _toStringList(entry['tags']),
    latitude: _toDouble(location?['latitude']),
    longitude: _toDouble(location?['longitude']),
    address: location?['address'] is String
        ? location!['address'] as String
        : null,
    timestamp:
        _toDateTime(entry['creationDate'])?.toLocal() ??
        _toDateTime(entry['modifiedDate'])?.toLocal() ??
        DateTime.now(),
    favorite: entry['starred'] == true,
  );
}

/// Which export format [processJournalZip] should read.
enum JournalZipFormat { chirp, dayOne }

/// Reads a Chirp Journal or Day One export from [zipPath] and copies its
/// media into `<appDirectory>/media/...`.
///
/// The archive is read from disk entry by entry rather than loaded into
/// memory, so large exports with video do not run the app out of memory.
/// Safe to call from `Isolate.run`.
JournalZipImportResult processJournalZip({
  required String zipPath,
  required String appDirectory,
  required JournalZipFormat format,
  DayOneTextConverter? convertDayOneText,
}) {
  final input = InputFileStream(zipPath);
  final entries = <JournalModel>[];
  final mediaPaths = <String>[];
  final letGo = <int>[];
  final badges = <String, int>{};
  var skipped = 0;

  try {
    final archive = ZipDecoder().decodeBuffer(input);
    final mediaRoot = p.join(appDirectory, 'media');

    for (final file in archive.files) {
      if (!file.isFile) continue;
      final name = file.name.replaceAll('\\', '/');

      if (format == JournalZipFormat.chirp && name == 'journal_entries.json') {
        final decoded = jsonDecode(utf8.decode(file.content as List<int>));
        if (decoded is! List) {
          throw const FormatException('journal_entries.json is not a list');
        }
        for (final raw in decoded) {
          final parsed = chirpEntryFromJson(raw);
          final entry = parsed == null ? null : entryForZipImport(parsed);
          entry == null ? skipped++ : entries.add(entry);
        }
        continue;
      }

      if (format == JournalZipFormat.chirp && name == letGoExportName) {
        try {
          final decoded = jsonDecode(utf8.decode(file.content as List<int>));
          final times = decoded is Map ? decoded['letGo'] : null;
          if (times is List) letGo.addAll(times.whereType<int>());
        } on FormatException {
          // * Damaged: the entries still import.
        }
        continue;
      }

      if (format == JournalZipFormat.chirp && name == badgesExportName) {
        try {
          final decoded = jsonDecode(utf8.decode(file.content as List<int>));
          final earned = decoded is Map ? decoded['badges'] : null;
          if (earned is Map) {
            for (final e in earned.entries) {
              final id = e.key, at = e.value;
              if (id is String && at is int) badges[id] = at;
            }
          }
        } on FormatException {
          // * Damaged: the entries still import.
        }
        continue;
      }

      if (format == JournalZipFormat.dayOne && name == 'Journal.json') {
        final decoded = jsonDecode(utf8.decode(file.content as List<int>));
        final list = decoded is Map ? decoded['entries'] : null;
        if (list is! List) {
          throw const FormatException('Journal.json has no entries list');
        }
        final convert = convertDayOneText ?? (String s) => s;
        for (final raw in list) {
          final entry = dayOneEntryFromJson(raw, convert);
          entry == null ? skipped++ : entries.add(entry);
        }
        continue;
      }

      final String? relativeTarget = switch (format) {
        JournalZipFormat.chirp when name.startsWith('media/') => name.substring(
          'media/'.length,
        ),
        JournalZipFormat.dayOne when name.startsWith('photos/') =>
          'images/${name.substring('photos/'.length)}',
        JournalZipFormat.dayOne when name.startsWith('videos/') =>
          'videos/${name.substring('videos/'.length)}',
        JournalZipFormat.dayOne when name.startsWith('audios/') =>
          'audio/${name.substring('audios/'.length)}',
        JournalZipFormat.dayOne when name.startsWith('pdfs/') =>
          'documents/${name.substring('pdfs/'.length)}',
        _ => null,
      };
      if (relativeTarget == null || isDerivedThumbnail(relativeTarget)) {
        continue;
      }

      final targetPath = safeJoin(mediaRoot, relativeTarget);
      if (targetPath == null) continue;

      final target = File(targetPath);
      target.parent.createSync(recursive: true);
      final output = OutputFileStream(targetPath);
      try {
        file.writeContent(output);
      } finally {
        output.closeSync();
      }
      mediaPaths.add(target.path);
    }
  } finally {
    input.closeSync();
  }

  return JournalZipImportResult(
    entries: entries,
    mediaPaths: mediaPaths,
    skippedEntries: skipped,
    letGo: letGo,
    badges: badges,
  );
}

/// Returns the imported entries that should be written. A live local copy
/// is kept whenever one has the same id, so an import never overwrites edits
/// made since the export. An entry deleted here is restored from the
/// import, changed at [now] (later than the deletion), so sync spreads the
/// restore instead of deleting it again.
List<JournalModel> entriesToMerge({
  required Iterable<JournalModel> imported,
  required Iterable<JournalModel> existing,
  DateTime? now,
}) {
  final local = {
    for (final entry in existing)
      if (entry.id != null) entry.id!: entry,
  };
  final restoredAt = now ?? DateTime.now();
  final seen = <String>{};
  final result = <JournalModel>[];
  for (final entry in imported) {
    final id = entry.id;
    if (id == null || !seen.add(id)) continue;
    final here = local[id];
    if (here == null) {
      result.add(entry);
    } else if (here.isDeleted && !entry.isDeleted) {
      final deletedAt = here.updatedAt;
      entry.updatedAt = restoredAt.isAfter(deletedAt)
          ? restoredAt
          : deletedAt.add(const Duration(milliseconds: 1));
      result.add(entry);
    }
  }
  return result;
}
