import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/journal_import.dart';
import 'package:chirp_journal/services/sync/sync_backend.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;

/// The folders under `media/` that hold entry media.
const mediaFolders = ['images', 'videos', 'audio'];

const _boxPrefix = 'journal_entries_';

/// Every media file name listed by a journal on this phone: each account's
/// box in [hiveDir] (the media folder is shared by all accounts), plus
/// [extra] entries such as open drafts.
///
/// Closed boxes are read from a copy of their bytes under another name, so
/// the scan never opens, or later closes, a box an account is using.
Future<Set<String>> mediaInUseOnPhone(
  Directory hiveDir, {
  Iterable<JournalModel> extra = const [],
}) async {
  final names = <String>{for (final entry in extra) ..._mediaOf(entry)};
  if (!await hiveDir.exists()) return names;
  var scan = 0;
  await for (final file in hiveDir.list()) {
    final base = p.basename(file.path);
    if (file is! File ||
        !base.startsWith(_boxPrefix) ||
        p.extension(base) != '.hive') {
      continue;
    }
    final boxName = p.basenameWithoutExtension(base);
    if (Hive.isBoxOpen(boxName)) {
      for (final entry in Hive.box<JournalModel>(boxName).values) {
        names.addAll(_mediaOf(entry));
      }
      continue;
    }
    final copy = await Hive.openBox<JournalModel>(
      'media_scan_${scan++}_${DateTime.now().microsecondsSinceEpoch}',
      bytes: await file.readAsBytes(),
    );
    try {
      for (final entry in copy.values) {
        names.addAll(_mediaOf(entry));
      }
    } finally {
      await copy.close();
    }
  }
  return names;
}

Iterable<String> _mediaOf(JournalModel entry) =>
    entryMedia(entry).map((m) => m.name);

/// Deletes media files under [mediaRoot] that no name in [inUse] accounts
/// for, with their cached thumbnails. A thumbnail (`<name>_512_resized.jpg`)
/// counts as used when its original is.
///
/// With [olderThan], files modified since then stay: they may belong to an
/// entry being written right now. With [only], just those paths are
/// considered. Files outside the media folders are never touched. Calls
/// [onDeleted] for each deleted file. Returns how many were deleted.
Future<int> deleteUnusedMediaFiles({
  required Directory mediaRoot,
  required Set<String> inUse,
  DateTime? olderThan,
  Iterable<String>? only,
  void Function(File file)? onDeleted,
}) async {
  final folders = {
    for (final folder in mediaFolders)
      p.normalize(p.join(mediaRoot.path, folder)),
  };
  final candidates = <File>[];
  if (only != null) {
    for (final path in only) {
      if (folders.contains(p.normalize(p.dirname(path)))) {
        candidates.add(File(path));
      }
    }
  } else {
    for (final folder in folders) {
      final dir = Directory(folder);
      if (!await dir.exists()) continue;
      await for (final item in dir.list(followLinks: false)) {
        if (item is File) candidates.add(item);
      }
    }
  }

  var deleted = 0;
  for (final file in candidates) {
    final name = p.basename(file.path);
    final original = name.replaceFirst(resizedThumbnailPattern, '');
    if (inUse.contains(original)) continue;
    try {
      if (!await file.exists()) continue;
      if (olderThan != null &&
          !(await file.lastModified()).isBefore(olderThan)) {
        continue;
      }
      await file.delete();
      deleted++;
      onDeleted?.call(file);
    } on FileSystemException {
      // * Gone or locked: tried again next time.
    }
  }
  return deleted;
}
