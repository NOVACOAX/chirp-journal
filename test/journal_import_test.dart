import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/journal_import.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tmp;
  late Directory appDir;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('journal_import_test');
    appDir = Directory(p.join(tmp.path, 'app'))..createSync();
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  String writeZip(Map<String, List<int>> files) {
    final archive = Archive();
    files.forEach((name, bytes) {
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    final path = p.join(tmp.path, 'export.zip');
    File(path).writeAsBytesSync(ZipEncoder().encode(archive)!);
    return path;
  }

  group('chirpEntryFromJson', () {
    test('accepts whole-number coordinates', () {
      final entry = chirpEntryFromJson({
        'id': 'a',
        'latitude': 12,
        'longitude': -1,
        'timestamp': '2024-03-01T10:00:00.000',
      })!;
      expect(entry.latitude, 12.0);
      expect(entry.longitude, -1.0);
    });

    test('fills a missing timestamp instead of returning null', () {
      final fallback = DateTime(2020);
      final entry = chirpEntryFromJson({
        'id': 'a',
      }, fallbackTimestamp: fallback)!;
      expect(entry.timestamp, fallback);
      expect(entry.images, isEmpty);
      expect(entry.favorite, isFalse);
    });

    test('rejects entries without an id', () {
      expect(chirpEntryFromJson({'json': 'x'}), isNull);
      expect(chirpEntryFromJson('not a map'), isNull);
    });

    test('keeps feelings, including unknown ids', () {
      final entry = chirpEntryFromJson({
        'id': 'a',
        'feelings': ['calm', 'future-feeling'],
      })!;
      expect(entry.feelings, ['calm', 'future-feeling']);
    });

    test('reads a missing feelings key as empty', () {
      expect(chirpEntryFromJson({'id': 'a'})!.feelings, isEmpty);
    });

    test('toJson round trip keeps mood and feelings', () {
      final original = JournalModel(
        id: 'e1',
        timestamp: DateTime(2024, 5, 6),
        mood: 4,
        feelings: ['calm', 'tired'],
      );
      final parsed = chirpEntryFromJson(
        jsonDecode(jsonEncode(original.toJson())),
      )!;
      expect(parsed.mood, 4);
      expect(parsed.feelings, ['calm', 'tired']);
    });

    test('toJson round trip keeps kind, people and privacy', () {
      final original = JournalModel(
        id: 'e1',
        timestamp: DateTime(2024, 5, 6),
        kind: 'tea',
        people: ['Sam', 'Alex'],
        privacyLevel: 1,
      );
      final parsed = chirpEntryFromJson(
        jsonDecode(jsonEncode(original.toJson())),
      )!;
      expect(parsed.kind, 'tea');
      expect(parsed.isTea, isTrue);
      expect(parsed.people, ['Sam', 'Alex']);
      expect(parsed.privacyLevel, 1);
    });

    test('keeps a kind this build does not know', () {
      final entry = chirpEntryFromJson({'id': 'a', 'kind': 'diary'})!;
      expect(entry.kind, 'diary');
      expect(entry.isRant, isFalse);
      expect(entry.isTea, isFalse);
    });

    test('reads missing kind and people as normal and empty', () {
      final entry = chirpEntryFromJson({'id': 'a'})!;
      expect(entry.kind, isNull);
      expect(entry.people, isEmpty);
    });

    test('ignores a kind or people of the wrong type', () {
      final entry = chirpEntryFromJson({
        'id': 'a',
        'kind': 7,
        'people': ['Sam', 3],
      })!;
      expect(entry.kind, isNull);
      expect(entry.people, ['Sam']);
    });

    test('round-trips JournalModel.toJson', () {
      final original = JournalModel(
        id: 'e1',
        json: '[{"insert":"hi\\n"}]',
        images: ['a.png'],
        labels: ['work'],
        latitude: 1.5,
        longitude: 2.5,
        address: 'Somewhere',
        timestamp: DateTime(2024, 5, 6, 7, 8),
        favorite: true,
      );
      final parsed = chirpEntryFromJson(
        jsonDecode(jsonEncode(original.toJson())),
      )!;
      expect(parsed.toJson(), original.toJson());
    });
  });

  group('vault entries', () {
    test('chirpEntryFromJson keeps sealed, updateDays and privacyLevel 2', () {
      final stub = JournalModel(
        id: 's1',
        timestamp: DateTime(2026, 12, 1),
        privacyLevel: 2,
        sealed: 'vault-1:QUJD',
        updateDays: [20261201, 20261205],
        images: ['v_0123.cjm'],
      );
      final back = chirpEntryFromJson(stub.toJson())!;
      expect(back.sealed, 'vault-1:QUJD');
      expect(back.updateDays, [20261201, 20261205]);
      expect(back.privacyLevel, 2);
      expect(back.images, ['v_0123.cjm']);
      expect(back.isVaultStub, isTrue);
    });

    test('chirpEntryFromJson skips updateDays items that are not ints', () {
      final back = chirpEntryFromJson({
        'id': 's1',
        'updateDays': [20261201, 'x', 2.5, null],
      })!;
      expect(back.updateDays, [20261201]);
    });

    test('entryForZipImport drops stubs', () {
      final stub = JournalModel(id: 's1', privacyLevel: 2, sealed: 'v:abc');
      expect(entryForZipImport(stub), isNull);
    });

    test('entryForZipImport turns vault and private entries into waiting', () {
      expect(
        entryForZipImport(JournalModel(id: 'a', privacyLevel: 2))!.privacyLevel,
        1,
      );
      expect(
        entryForZipImport(JournalModel(id: 'b', privacyLevel: 1))!.privacyLevel,
        1,
      );
      expect(entryForZipImport(JournalModel(id: 'c'))!.privacyLevel, 0);
    });

    test('processJournalZip leaves stubs out and imports vault entries as '
        'waiting', () {
      final zipPath = writeZip({
        'journal_entries.json': utf8.encode(
          jsonEncode([
            {'id': 'stub', 'privacyLevel': 2, 'sealed': 'v:abc'},
            {'id': 'opened', 'privacyLevel': 2, 'json': '[]'},
            {'id': 'plain'},
          ]),
        ),
      });
      final result = processJournalZip(
        zipPath: zipPath,
        appDirectory: appDir.path,
        format: JournalZipFormat.chirp,
      );
      expect(result.entries.map((e) => e.id), ['opened', 'plain']);
      expect(result.entries.first.privacyLevel, 1);
      expect(result.entries.last.privacyLevel, 0);
      expect(result.skippedEntries, 1);
    });
  });

  group('processJournalZip (Chirp format)', () {
    test('imports entries and media, skips thumbnails and zip-slip paths', () {
      final zipPath = writeZip({
        'journal_entries.json': utf8.encode(
          jsonEncode([
            {'id': 'e1', 'timestamp': '2024-01-01T00:00:00.000', 'latitude': 3},
            {'json': 'no id'},
            {'id': 'e2'},
          ]),
        ),
        'media/images/photo.png': [1, 2, 3],
        'media/images/photo.png_150_resized.png': [9],
        'media/../../escaped.txt': [6, 6, 6],
      });

      final result = processJournalZip(
        zipPath: zipPath,
        appDirectory: appDir.path,
        format: JournalZipFormat.chirp,
      );

      expect(result.entries.map((e) => e.id), ['e1', 'e2']);
      expect(result.entries.first.latitude, 3.0);
      expect(result.entries.last.timestamp, isNotNull);
      expect(result.skippedEntries, 1);

      final photo = File(p.join(appDir.path, 'media/images/photo.png'));
      expect(photo.readAsBytesSync(), [1, 2, 3]);
      expect(result.mediaPaths, [photo.path]);
      expect(
        File(
          p.join(appDir.path, 'media/images/photo.png_150_resized.png'),
        ).existsSync(),
        isFalse,
      );
      expect(File(p.join(tmp.path, 'escaped.txt')).existsSync(), isFalse);
    });

    test('throws FormatException when the entries file is not a list', () {
      final zipPath = writeZip({
        'journal_entries.json': utf8.encode('{"oops": true}'),
      });
      expect(
        () => processJournalZip(
          zipPath: zipPath,
          appDirectory: appDir.path,
          format: JournalZipFormat.chirp,
        ),
        throwsFormatException,
      );
    });

    test('reads the let-go times written next to the entries', () {
      final zipPath = writeZip({
        'journal_entries.json': utf8.encode(jsonEncode([])),
        letGoExportName: utf8.encode(letGoExportJson([5])),
      });

      final result = processJournalZip(
        zipPath: zipPath,
        appDirectory: appDir.path,
        format: JournalZipFormat.chirp,
      );

      expect(jsonDecode(letGoExportJson([5])), {
        'letGo': [5],
      });
      expect(result.letGo, [5]);
      // * Not media: nothing is written to the app's folders.
      expect(result.mediaPaths, isEmpty);
    });

    test('an export without let-go times reads as none', () {
      final zipPath = writeZip({
        'journal_entries.json': utf8.encode(jsonEncode([])),
      });
      final result = processJournalZip(
        zipPath: zipPath,
        appDirectory: appDir.path,
        format: JournalZipFormat.chirp,
      );
      expect(result.letGo, isEmpty);
    });

    test('a damaged let-go file is skipped, not the whole import', () {
      final zipPath = writeZip({
        'journal_entries.json': utf8.encode(
          jsonEncode([
            {'id': 'e1'},
          ]),
        ),
        letGoExportName: utf8.encode('{"letGo": [1, "x", 2.5, 3]'),
      });
      final result = processJournalZip(
        zipPath: zipPath,
        appDirectory: appDir.path,
        format: JournalZipFormat.chirp,
      );
      expect(result.entries.single.id, 'e1');
      expect(result.letGo, isEmpty);
    });

    test('keeps only whole-number let-go times', () {
      final zipPath = writeZip({
        letGoExportName: utf8.encode('{"letGo": [1, "x", 2.5, 3]}'),
      });
      final result = processJournalZip(
        zipPath: zipPath,
        appDirectory: appDir.path,
        format: JournalZipFormat.chirp,
      );
      expect(result.letGo, [1, 3]);
    });

    test('reads earned badges written next to the entries', () {
      final zipPath = writeZip({
        'journal_entries.json': utf8.encode(jsonEncode([])),
        badgesExportName: utf8.encode(
          badgesExportJson({'streak-3': 10, 'entries-1': 20}),
        ),
      });

      final result = processJournalZip(
        zipPath: zipPath,
        appDirectory: appDir.path,
        format: JournalZipFormat.chirp,
      );

      expect(jsonDecode(badgesExportJson({'streak-3': 10, 'entries-1': 20})), {
        'badges': {'entries-1': 20, 'streak-3': 10},
      });
      expect(result.badges, {'entries-1': 20, 'streak-3': 10});
      // * Not media: nothing is written to the app's folders.
      expect(result.mediaPaths, isEmpty);
    });

    test('an export without badges reads none', () {
      final zipPath = writeZip({
        'journal_entries.json': utf8.encode(jsonEncode([])),
      });

      final result = processJournalZip(
        zipPath: zipPath,
        appDirectory: appDir.path,
        format: JournalZipFormat.chirp,
      );

      expect(result.badges, isEmpty);
    });

    test('malformed badge values are skipped', () {
      final zipPath = writeZip({
        'journal_entries.json': utf8.encode(jsonEncode([])),
        badgesExportName: utf8.encode(
          '{"badges": {"entries-1": 5, "a": "x", "b": 2.5, "c": null, '
          '"streak-3": 7}}',
        ),
      });

      final result = processJournalZip(
        zipPath: zipPath,
        appDirectory: appDir.path,
        format: JournalZipFormat.chirp,
      );

      expect(result.badges, {'entries-1': 5, 'streak-3': 7});
    });

    test(
      'a damaged or oddly shaped badges file is skipped, not the import',
      () {
        for (final body in [
          '{"badges": {"entries-1": 5}',
          '[1, 2]',
          '{"badges": [1]}',
        ]) {
          final zipPath = writeZip({
            'journal_entries.json': utf8.encode(
              jsonEncode([
                {'id': 'e1'},
              ]),
            ),
            badgesExportName: utf8.encode(body),
          });

          final result = processJournalZip(
            zipPath: zipPath,
            appDirectory: appDir.path,
            format: JournalZipFormat.chirp,
          );

          expect(result.entries.single.id, 'e1', reason: body);
          expect(result.badges, isEmpty, reason: body);
        }
      },
    );
  });

  group('processJournalZip (Day One format)', () {
    test('maps entries and media folders', () {
      final zipPath = writeZip({
        'Journal.json': utf8.encode(
          jsonEncode({
            'entries': [
              {
                'uuid': 'd1',
                'text': 'Hello',
                'creationDate': '2023-06-01T12:00:00Z',
                'starred': true,
                'location': {'latitude': 10, 'longitude': 20.5},
                'photos': [
                  {'md5': 'abc', 'type': 'jpeg'},
                ],
              },
              {'uuid': 'd2'},
            ],
          }),
        ),
        'photos/abc.jpeg': [7],
      });

      final result = processJournalZip(
        zipPath: zipPath,
        appDirectory: appDir.path,
        format: JournalZipFormat.dayOne,
        convertDayOneText: (t) => 'converted:$t',
      );

      final d1 = result.entries.first;
      expect(d1.id, 'd1');
      expect(d1.json, 'converted:Hello');
      expect(d1.favorite, isTrue);
      expect(d1.latitude, 10.0);
      expect(d1.images, ['abc.jpeg']);
      expect(d1.timestamp, DateTime.utc(2023, 6, 1, 12).toLocal());
      expect(result.entries.last.timestamp, isNotNull);
      expect(
        File(p.join(appDir.path, 'media/images/abc.jpeg')).readAsBytesSync(),
        [7],
      );
    });
  });

  test('entriesToMerge keeps local copies and drops duplicate ids', () {
    final imported = [
      JournalModel(id: 'local', timestamp: DateTime(2024)),
      JournalModel(id: 'new', timestamp: DateTime(2024)),
      JournalModel(id: 'new', timestamp: DateTime(2025)),
      JournalModel(timestamp: DateTime(2024)),
    ];
    final merged = entriesToMerge(
      imported: imported,
      existing: [JournalModel(id: 'local', timestamp: DateTime(2024))],
    );
    expect(merged.map((e) => e.id), ['new']);
    expect(merged.single.timestamp, DateTime(2024));
  });

  group('entriesToMerge with deleted entries', () {
    final now = DateTime(2026, 12, 10, 12);
    JournalModel deleted(String id, DateTime at) =>
        JournalModel(id: id, timestamp: DateTime(2024))..markDeleted(at);

    test('restores an entry deleted here, changed now', () {
      final imported = JournalModel(
        id: 'gone',
        json: 'back',
        images: ['a.jpg'],
        timestamp: DateTime(2024),
        updatedAt: DateTime(2024, 6),
      );

      final merged = entriesToMerge(
        imported: [imported],
        existing: [deleted('gone', DateTime(2026, 12, 1))],
        now: now,
      );

      expect(merged.single.json, 'back');
      expect(merged.single.images, ['a.jpg']);
      expect(merged.single.isDeleted, isFalse);
      expect(merged.single.updatedAt, now);
    });

    test(
      'a restore is newer than the deletion even if the clock is behind',
      () {
        final deletedAt = now.add(const Duration(hours: 1));

        final merged = entriesToMerge(
          imported: [JournalModel(id: 'gone', timestamp: DateTime(2024))],
          existing: [deleted('gone', deletedAt)],
          now: now,
        );

        expect(merged.single.updatedAt.isAfter(deletedAt), isTrue);
      },
    );

    test('an imported deletion does not restore anything', () {
      final merged = entriesToMerge(
        imported: [deleted('gone', DateTime(2025))],
        existing: [deleted('gone', DateTime(2026))],
        now: now,
      );

      expect(merged, isEmpty);
    });
  });

  test('safeJoin rejects paths outside the root', () {
    expect(safeJoin('/root', 'a/b.png'), p.join('/root', 'a/b.png'));
    expect(safeJoin('/root', '../x'), isNull);
    expect(safeJoin('/root', 'a/../../x'), isNull);
  });

  test('isDerivedThumbnail matches old and new thumbnails, not originals', () {
    expect(isDerivedThumbnail('media/images/a.jpg_150_resized.png'), isTrue);
    expect(isDerivedThumbnail('media/images/a.jpg_512_resized.jpg'), isTrue);
    expect(
      isDerivedThumbnail('media/images/a.jpg_512_resized.jpg.partial'),
      isTrue,
    );
    expect(isDerivedThumbnail('media/images/a.jpg'), isFalse);
    expect(isDerivedThumbnail('media/images/resized.jpg'), isFalse);
  });
}
