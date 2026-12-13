import 'dart:io';

import 'package:chirp_journal/services/journal_import.dart';

/// Runs [body] with a fresh folder under [parent] for an export's working
/// files (the JSON and the zip, which can hold decrypted vault entries),
/// and deletes the folder afterwards, whether or not [body] succeeds.
Future<T> withExportWorkDir<T>(
  Directory parent,
  Future<T> Function(Directory dir) body,
) async {
  final dir = await parent.createTemp('export_');
  try {
    return await body(dir);
  } finally {
    try {
      if (await dir.exists()) await dir.delete(recursive: true);
    } on FileSystemException {
      // * In the cache folder: the system clears it in time.
    }
  }
}

/// Deletes the working files older versions left in [documents] after a
/// ZIP export: they sit in app storage, which Android backs up.
Future<void> removeOldExportFiles(Directory documents) async {
  if (!await documents.exists()) return;
  final names = {'journal_entries.json', letGoExportName, badgesExportName};
  final zip = RegExp(r'^chirp_journal_entries_[\d-]+\.zip$');
  await for (final item in documents.list()) {
    if (item is! File) continue;
    final name = item.uri.pathSegments.last;
    if (!names.contains(name) && !zip.hasMatch(name)) continue;
    try {
      await item.delete();
    } on FileSystemException {
      // * Tried again on the next export.
    }
  }
}
