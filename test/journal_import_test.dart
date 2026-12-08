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
    final merged = entriesToMerge(imported: imported, existingIds: {'local'});
    expect(merged.map((e) => e.id), ['new']);
    expect(merged.single.timestamp, DateTime(2024));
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
