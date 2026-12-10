import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/media_cleanup.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory root;
  late Directory mediaRoot;
  final old = DateTime(2026, 1, 1);
  final cutoff = DateTime(2026, 6, 1);

  setUp(() async {
    root = await Directory.systemTemp.createTemp('media_cleanup');
    mediaRoot = Directory(p.join(root.path, 'media'));
  });
  tearDown(() => root.deleteSync(recursive: true));

  File put(String relative, {DateTime? modified}) {
    final file = File(p.join(root.path, 'media', relative))
      ..createSync(recursive: true)
      ..writeAsStringSync(relative);
    file.setLastModifiedSync(modified ?? old);
    return file;
  }

  bool exists(String relative) =>
      File(p.join(root.path, 'media', relative)).existsSync();

  group('deleteUnusedMediaFiles', () {
    test('deletes files no entry lists and keeps the rest', () async {
      put('images/used.jpg');
      put('images/unused.jpg');
      put('videos/unused.mp4');
      put('audio/used.m4a');

      final deleted = await deleteUnusedMediaFiles(
        mediaRoot: mediaRoot,
        inUse: {'used.jpg', 'used.m4a'},
        olderThan: cutoff,
      );

      expect(deleted, 2);
      expect(exists('images/used.jpg'), isTrue);
      expect(exists('audio/used.m4a'), isTrue);
      expect(exists('images/unused.jpg'), isFalse);
      expect(exists('videos/unused.mp4'), isFalse);
    });

    test('a thumbnail goes with its original', () async {
      put('images/used.jpg');
      put('images/used.jpg_512_resized.jpg');
      put('images/gone.jpg_512_resized.jpg');
      put('images/gone.jpg_150_resized.png');

      await deleteUnusedMediaFiles(
        mediaRoot: mediaRoot,
        inUse: {'used.jpg'},
        olderThan: cutoff,
      );

      expect(exists('images/used.jpg_512_resized.jpg'), isTrue);
      expect(exists('images/gone.jpg_512_resized.jpg'), isFalse);
      expect(exists('images/gone.jpg_150_resized.png'), isFalse);
    });

    test('files newer than the cutoff stay', () async {
      put('images/just_added.jpg', modified: DateTime(2026, 7, 1));

      final deleted = await deleteUnusedMediaFiles(
        mediaRoot: mediaRoot,
        inUse: {},
        olderThan: cutoff,
      );

      expect(deleted, 0);
      expect(exists('images/just_added.jpg'), isTrue);
    });

    test('with no cutoff, new files go too', () async {
      put('images/just_added.jpg', modified: DateTime(2026, 7, 1));

      await deleteUnusedMediaFiles(mediaRoot: mediaRoot, inUse: {});

      expect(exists('images/just_added.jpg'), isFalse);
    });

    test('only the given files are considered', () async {
      final imported = put('images/imported.jpg');
      put('images/other.jpg');

      await deleteUnusedMediaFiles(
        mediaRoot: mediaRoot,
        inUse: {},
        only: [imported.path],
      );

      expect(exists('images/imported.jpg'), isFalse);
      expect(exists('images/other.jpg'), isTrue);
    });

    test('files outside the media folders are never touched', () async {
      put('notes.txt');
      put('images/nested/deep.jpg');
      final outside = File(p.join(root.path, 'journal.hive'))
        ..writeAsStringSync('x');

      await deleteUnusedMediaFiles(
        mediaRoot: mediaRoot,
        inUse: {},
        only: [outside.path],
      );
      await deleteUnusedMediaFiles(mediaRoot: mediaRoot, inUse: {});

      expect(exists('notes.txt'), isTrue);
      expect(exists('images/nested/deep.jpg'), isTrue);
      expect(outside.existsSync(), isTrue);
    });

    test('a missing media folder is fine', () async {
      expect(await deleteUnusedMediaFiles(mediaRoot: mediaRoot, inUse: {}), 0);
    });
  });

  group('mediaInUseOnPhone', () {
    setUp(() {
      Hive.init(root.path);
      if (!Hive.isAdapterRegistered(0)) {
        Hive.registerAdapter(JournalModelAdapter());
      }
    });
    tearDown(() => Hive.close());

    test('collects media from every account, open or not', () async {
      final open = await Hive.openBox<JournalModel>('journal_entries_me');
      await open.put(
        'a',
        JournalModel(id: 'a', images: ['mine.jpg'], timestamp: old),
      );
      final other = await Hive.openBox<JournalModel>('journal_entries_you');
      await other.put(
        'b',
        JournalModel(
          id: 'b',
          videos: ['yours.mp4'],
          audio: ['yours.m4a'],
          timestamp: old,
        ),
      );
      await other.close();

      final inUse = await mediaInUseOnPhone(
        root,
        extra: [
          JournalModel(id: 'draft', images: ['draft.jpg'], timestamp: old),
        ],
      );

      expect(inUse, {'mine.jpg', 'yours.mp4', 'yours.m4a', 'draft.jpg'});
      expect(Hive.isBoxOpen('journal_entries_me'), isTrue);
      expect(Hive.isBoxOpen('journal_entries_you'), isFalse);
      expect(
        root.listSync().map((f) => p.basename(f.path)),
        isNot(contains(startsWith('media_scan'))),
      );
    });
  });
}
