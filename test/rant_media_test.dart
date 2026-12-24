import 'dart:io';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/entry_media.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Media added to a rant leaves no copy behind once it is let go, and
/// nothing about it reaches analytics.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
  late Directory root;
  late Directory cache;
  late List<String> events;

  JournalModel entry(String id) => JournalModel(
    id: id,
    json: '[{"insert":"\\n"}]',
    timestamp: DateTime(2026, 12, 9, 9),
    images: [],
    videos: [],
    audio: [],
  );

  /// A file a picker, cropper or recorder left in the cache.
  File picked(String name, {Directory? folder}) =>
      File('${(folder ?? cache).path}/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync(name);

  Future<List<String>> pending() async =>
      (await SharedPreferences.getInstance()).getStringList(
        DraftEntries.pendingMediaKey,
      ) ??
      [];

  /// Every file left under [dir].
  List<String> filesIn(Directory dir) => [
    for (final f in dir.listSync(recursive: true))
      if (f is File) f.path.substring(dir.path.length + 1),
  ];

  setUp(() {
    root = Directory.systemTemp.createTempSync('rant_media_test');
    cache = Directory('${root.path}/cache')..createSync();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, (call) async {
          if (call.method == 'getTemporaryDirectory') return cache.path;
          return null;
        });
    SharedPreferences.setMockInitialValues({});
    appData.value = AppData()..directory = '${root.path}/storage';
    DraftEntries.reset();
    events = [];
    Analytics.debugEvents = (name, _) => events.add(name);
  });

  tearDown(() {
    Analytics.debugEvents = null;
    DraftEntries.reset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(pathProvider, null);
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  group('savePickedFiles', () {
    test('copies media in and deletes the temporary source', () async {
      final source = picked('scaled_photo.jpg');

      final media = await savePickedFiles(
        [source],
        FileSelectType.image,
        entry: entry('e1'),
      );

      expect(media.names, hasLength(1));
      expect(
        File(
          '${root.path}/storage/media/images/${media.names.single}',
        ).existsSync(),
        isTrue,
      );
      expect(source.existsSync(), isFalse);
    });

    test('never deletes a source outside the temporary folders', () async {
      final elsewhere = Directory(
        '${Directory.current.path}/build/rant_media_test',
      );
      addTearDown(() {
        if (elsewhere.existsSync()) elsewhere.deleteSync(recursive: true);
      });
      final source = picked('kept.jpg', folder: elsewhere);

      final media = await savePickedFiles([source], FileSelectType.image);

      expect(media.names, hasLength(1));
      expect(source.existsSync(), isTrue);
    });

    test('never deletes a file in media storage', () async {
      final stored = picked(
        'MA_IMG-1.jpg',
        folder: Directory('${root.path}/storage/media/images'),
      );
      expect(await AppFunctions().deleteTempCopy(stored), isFalse);
      expect(stored.existsSync(), isTrue);
    });

    test('tracks a draft\'s file before copying it in', () async {
      DraftEntries.start(entry('d1'));
      // * No storage folder: the copy fails, but the name was already
      // * tracked, as it would be if the app were killed mid-copy.
      appData.value = AppData();

      final media = await savePickedFiles(
        [picked('photo.jpg')],
        FileSelectType.image,
        entry: entry('d1'),
      );

      expect(media.isEmpty, isTrue);
      final items = await pending();
      expect(items, hasLength(1));
      expect(items.single, startsWith('d1|image:MA_IMG-'));
    });

    test('logs add_media for a normal entry', () async {
      await savePickedFiles(
        [picked('photo.jpg')],
        FileSelectType.image,
        entry: entry('e1'),
      );
      expect(events, ['add_media']);
    });

    test('logs nothing for a rant', () async {
      DraftEntries.start(entry('d1'));
      await savePickedFiles(
        [picked('photo.jpg')],
        FileSelectType.image,
        entry: entry('d1'),
      );
      expect(events, isEmpty);
    });
  });

  group('saveLibraryFiles', () {
    test('saves photos and videos picked together, each in its list', () async {
      final e = entry('e1');
      final saved = await saveLibraryFiles(
        [picked('a.jpg'), picked('b.MOV'), picked('c.heic'), picked('d.mp4')],
        entry: e,
        pickedSince: DateTime.now(),
      );
      for (final media in saved) {
        attachMedia(e, media);
      }
      expect(e.images, hasLength(2));
      expect(e.videos, hasLength(2));
      expect(filesIn(cache), isEmpty);
    });

    test('a rant keeps its videos while the picker\'s copies go', () async {
      final e = entry('d1');
      DraftEntries.start(e);
      final photos = Directory(
        '${cache.path}/0a1b2c3d-0000-4000-8000-000000000001',
      );
      final videos = Directory(
        '${cache.path}/0a1b2c3d-0000-4000-8000-000000000002',
      );
      final saved = await saveLibraryFiles(
        [picked('a.jpg', folder: photos), picked('b.mp4', folder: videos)],
        entry: e,
        pickedSince: DateTime.now(),
      );
      expect([for (final m in saved) m.kind], [Filetype.image, Filetype.video]);
      expect(filesIn(cache), isEmpty);
      expect(await pending(), hasLength(2));
    });

    test('nothing picked saves nothing', () async {
      expect(await saveLibraryFiles([], pickedSince: DateTime.now()), isEmpty);
    });
  });

  group('Analytics', () {
    test('stays quiet while a draft is open', () async {
      DraftEntries.start(entry('d1'));
      Analytics.logEvent(name: 'image_pasted', parameters: {'entry_id': 'd1'});
      Analytics.logAddMedia(type: FileSelectType.image);
      Analytics.logEntryCreate(
        page: NewEntryPageType.home,
        buttonClicked: NewEntryButtonType.quickAction,
      );
      expect(events, isEmpty);

      DraftEntries.take('d1');
      Analytics.logAddMedia(type: FileSelectType.image);
      expect(events, ['add_media']);
    });
  });

  group('Letting a rant go', () {
    test('leaves no copy of its media in the cache or storage', () async {
      DraftEntries.start(entry('d1'));
      final started = DateTime.now();
      // * image_picker's untouched copy of a gallery pick, in a UUID folder,
      // * and the re-encoded copy it hands back.
      final original = picked(
        '0f8fad5b-d9cb-469f-a165-70867728950e/IMG_0001.jpg',
      );
      final photo = picked('scaled_IMG_0001.jpg');
      final video = picked('VID_0001.mp4');
      final voice = picked('1765270000000.m4a');
      // * Unrelated cache files stay.
      final unrelated = picked('sync/other.bin');

      final photos = await savePickedFiles(
        [photo],
        FileSelectType.image,
        entry: entry('d1'),
        pickedSince: started,
      );
      final videos = await savePickedFiles(
        [video],
        FileSelectType.video,
        entry: entry('d1'),
      );
      final audio = await savePickedFiles(
        [voice],
        FileSelectType.audioCapture,
        entry: entry('d1'),
      );
      expect(original.existsSync(), isFalse);
      // * The carousel's thumbnail for the video.
      final thumbnail = await AppFunctions().videoThumbnailFile(
        videos.names.single,
      );
      thumbnail.writeAsStringSync('png');

      DraftEntries.take('d1');
      await DraftEntries.discardMedia('d1');

      expect(photos.names, hasLength(1));
      expect(audio.names, hasLength(1));
      expect(filesIn(cache), ['sync/other.bin']);
      expect(unrelated.existsSync(), isTrue);
      expect(filesIn(Directory('${root.path}/storage')), isEmpty);
      expect(await pending(), isEmpty);
      expect(events, isEmpty);
    });

    test('picker folders from before the pick are left alone', () async {
      final older = picked('1b4e28ba-2fa1-11d2-883f-0016d3cca427/old.jpg');
      Process.runSync('touch', ['-t', '202001010000', older.parent.path]);
      DraftEntries.start(entry('d1'));

      await savePickedFiles(
        [picked('scaled_new.jpg')],
        FileSelectType.image,
        entry: entry('d1'),
        pickedSince: DateTime.now(),
      );

      expect(older.existsSync(), isTrue);
    });
  });
}
