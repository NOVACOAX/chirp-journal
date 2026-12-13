import 'dart:io';

import 'package:chirp_journal/services/export_files.dart';
import 'package:chirp_journal/services/journal_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('export_files'));
  tearDown(() => root.deleteSync(recursive: true));

  test('the work folder is deleted after the export', () async {
    late Directory used;
    await withExportWorkDir(root, (dir) async {
      used = dir;
      File('${dir.path}/journal_entries.json').writeAsStringSync('secret');
    });
    expect(used.existsSync(), isFalse);
    expect(root.listSync(), isEmpty);
  });

  test('the work folder is deleted when the export fails', () async {
    late Directory used;
    await expectLater(
      withExportWorkDir(root, (dir) async {
        used = dir;
        File('${dir.path}/journal_entries.json').writeAsStringSync('secret');
        throw StateError('disk full');
      }),
      throwsStateError,
    );
    expect(used.existsSync(), isFalse);
  });

  test('copies left by older exports are removed, nothing else', () async {
    for (final name in [
      'journal_entries.json',
      'chirp_journal_entries_13-12-2026.zip',
      letGoExportName,
      badgesExportName,
      'keep_me.txt',
    ]) {
      File('${root.path}/$name').writeAsStringSync('x');
    }
    await removeOldExportFiles(root);
    expect(root.listSync().map((f) => f.uri.pathSegments.last), [
      'keep_me.txt',
    ]);
  });
}
