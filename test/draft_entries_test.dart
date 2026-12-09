import 'dart:async';
import 'dart:io';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The real controller on a real Hive box, without the start-up work that
/// needs the rest of the app. Rebuilds the lists on box changes, as the real
/// one does.
class _Entries extends JournalEntriesController {
  StreamSubscription<BoxEvent>? _watch;

  @override
  // ignore: must_call_super
  void onInit() {
    updateJournalEntriesList();
    _watch = journalBox.watch().listen((_) => updateJournalEntriesList());
  }

  @override
  // ignore: must_call_super
  void onClose() => _watch?.cancel();
}

/// Counts sync requests instead of syncing.
class _Sync extends SyncService {
  int scheduled = 0;

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}

  @override
  void scheduleSoon() => scheduled++;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  JournalModel entry(String id, {List<String>? images}) => JournalModel(
    id: id,
    json: '[{"insert":"$id\\n"}]',
    timestamp: DateTime(2026, 12, 9, 9),
    images: images ?? [],
    videos: [],
    audio: [],
  );

  File media(String folder, String name) =>
      File('${tempDir.path}/media/$folder/$name');

  File makeMedia(String folder, String name) => media(folder, name)
    ..createSync(recursive: true)
    ..writeAsStringSync(name);

  Future<List<String>> pending() async =>
      (await SharedPreferences.getInstance()).getStringList(
        'rantPendingMedia',
      ) ??
      [];

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('draft_entries_test');
    SharedPreferences.setMockInitialValues({});
    appData.value = AppData()..directory = tempDir.path;
    DraftEntries.reset();
  });

  tearDown(() {
    DraftEntries.reset();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('DraftEntries in memory', () {
    test('start, isDraft, get and take', () {
      final draft = entry('d1');
      expect(DraftEntries.isDraft('d1'), isFalse);
      DraftEntries.start(draft);
      expect(DraftEntries.isDraft('d1'), isTrue);
      expect(DraftEntries.get('d1'), same(draft));
      expect(DraftEntries.get('other'), isNull);

      expect(DraftEntries.take('d1'), same(draft));
      expect(DraftEntries.isDraft('d1'), isFalse);
      expect(DraftEntries.get('d1'), isNull);
      expect(DraftEntries.take('d1'), isNull);
    });

    test('update replaces the draft and bumps entryRevision', () {
      DraftEntries.start(entry('d1'));
      final before = entryRevision.value;
      final edited = entry('d1')..json = '[{"insert":"edited\\n"}]';
      DraftEntries.update(edited);
      expect(DraftEntries.get('d1'), same(edited));
      expect(entryRevision.value, before + 1);
    });

    test('findEntry finds a draft', () {
      DraftEntries.start(entry('d1'));
      expect(findEntry('d1')?.id, 'd1');
    });
  });

  group('Pending media', () {
    test('trackMedia records draft, type and name', () async {
      await DraftEntries.trackMedia('d1', MediaType.image, 'a.png');
      await DraftEntries.trackMedia('d1', MediaType.video, 'b.mp4');
      await DraftEntries.trackMedia('d2', MediaType.audio, 'c.m4a');
      expect(await pending(), [
        'd1|image:a.png',
        'd1|video:b.mp4',
        'd2|audio:c.m4a',
      ]);
    });

    test('trackIfDraft tracks only for drafts', () async {
      await DraftEntries.trackIfDraft(entry('e1'), Filetype.image, ['n.png']);
      expect(await pending(), isEmpty);

      DraftEntries.start(entry('d1'));
      await DraftEntries.trackIfDraft(entry('d1'), Filetype.video, [
        'a.mp4',
        'b.mp4',
      ]);
      await DraftEntries.trackIfDraft(entry('d1'), Filetype.doc, ['x.pdf']);
      await DraftEntries.trackIfDraft(null, Filetype.image, ['y.png']);
      expect(await pending(), ['d1|video:a.mp4', 'd1|video:b.mp4']);
    });

    test('concurrent trackMedia calls all land', () async {
      await Future.wait([
        for (var i = 0; i < 5; i++)
          DraftEntries.trackMedia('d1', MediaType.image, '$i.png'),
      ]);
      expect((await pending()).toSet(), {
        for (var i = 0; i < 5; i++) 'd1|image:$i.png',
      });
    });

    test('keepMedia forgets the draft\'s items and keeps the files', () async {
      final file = makeMedia('images', 'a.png');
      await DraftEntries.trackMedia('d1', MediaType.image, 'a.png');
      await DraftEntries.keepMedia('d1');
      expect(await pending(), isEmpty);
      expect(file.existsSync(), isTrue);
    });

    test('discardMedia deletes every file of the draft', () async {
      final image = makeMedia('images', 'a.png');
      final video = makeMedia('videos', 'b.mp4');
      final audio = makeMedia('audio', 'c.m4a');
      await DraftEntries.trackMedia('d1', MediaType.image, 'a.png');
      await DraftEntries.trackMedia('d1', MediaType.video, 'b.mp4');
      await DraftEntries.trackMedia('d1', MediaType.audio, 'c.m4a');

      await DraftEntries.discardMedia('d1');

      expect(await pending(), isEmpty);
      expect(image.existsSync(), isFalse);
      expect(video.existsSync(), isFalse);
      expect(audio.existsSync(), isFalse);
    });

    group('two drafts open at once', () {
      late File first;
      late File second;

      setUp(() async {
        DraftEntries.start(entry('d1', images: ['first.png']));
        DraftEntries.start(entry('d2', images: ['second.png']));
        first = makeMedia('images', 'first.png');
        second = makeMedia('images', 'second.png');
        await DraftEntries.trackMedia('d1', MediaType.image, 'first.png');
        await DraftEntries.trackMedia('d2', MediaType.image, 'second.png');
      });

      test('letting one go keeps the other\'s media', () async {
        DraftEntries.take('d2');
        await DraftEntries.discardMedia('d2');
        expect(second.existsSync(), isFalse);
        expect(first.existsSync(), isTrue);
        expect(await pending(), ['d1|image:first.png']);
      });

      test('keeping one still lets the other go cleanly', () async {
        DraftEntries.take('d2');
        await DraftEntries.keepMedia('d2');
        expect(await pending(), ['d1|image:first.png']);

        DraftEntries.take('d1');
        await DraftEntries.discardMedia('d1');
        expect(first.existsSync(), isFalse);
        expect(second.existsSync(), isTrue);
        expect(await pending(), isEmpty);
      });

      test('sign-out deletes both drafts\' media', () async {
        await DraftEntries.discardAll();
        expect(DraftEntries.hasOpen, isFalse);
        expect(first.existsSync(), isFalse);
        expect(second.existsSync(), isFalse);
        expect(await pending(), isEmpty);
      });
    });

    test('a file that cannot be deleted does not stop the rest', () async {
      // A file in a read-only folder: it exists but deleting it fails.
      final stuck = makeMedia('videos', 'stuck.mp4');
      Process.runSync('chmod', ['555', stuck.parent.path]);
      addTearDown(() => Process.runSync('chmod', ['755', stuck.parent.path]));
      final after = makeMedia('images', 'after.png');
      await DraftEntries.trackMedia('d1', MediaType.video, 'stuck.mp4');
      await DraftEntries.trackMedia('d1', MediaType.image, 'after.png');

      expect(
        await AppFunctions().deleteFile(
          name: 'stuck.mp4',
          type: Filetype.video,
        ),
        isFalse,
      );
      await DraftEntries.discardMedia('d1');

      expect(stuck.existsSync(), isTrue);
      expect(after.existsSync(), isFalse);
      expect(await pending(), isEmpty);
    });

    test('sweepOnStart deletes pending files no entry lists', () async {
      final orphan = makeMedia('images', 'orphan.png');
      final kept = makeMedia('images', 'kept.png');
      final other = makeMedia('images', 'other.png');
      await DraftEntries.trackMedia('gone', MediaType.image, 'orphan.png');
      await DraftEntries.trackMedia('gone', MediaType.image, 'kept.png');

      await DraftEntries.sweepOnStart([
        entry('e1', images: ['kept.png']),
      ]);

      expect(await pending(), isEmpty);
      expect(orphan.existsSync(), isFalse);
      expect(kept.existsSync(), isTrue);
      // * Never touches files it wasn't tracking.
      expect(other.existsSync(), isTrue);
    });

    test('sweepOnStart leaves the media of an open draft alone', () async {
      final file = makeMedia('images', 'draft.png');
      // Tracked before it is copied in, so the draft doesn't list it yet.
      await DraftEntries.trackMedia('d1', MediaType.image, 'draft.png');
      DraftEntries.start(entry('d1'));

      await DraftEntries.sweepOnStart(const []);

      expect(file.existsSync(), isTrue);
      expect(await pending(), ['d1|image:draft.png']);
    });

    test('sweepOnStart treats items from older builds as orphans', () async {
      final orphan = makeMedia('images', 'old.png');
      final kept = makeMedia('images', 'kept.png');
      SharedPreferences.setMockInitialValues({
        'rantPendingMedia': ['image:old.png', 'image:kept.png'],
      });

      // * Keep and let go of a draft never touch them.
      await DraftEntries.keepMedia('d1');
      await DraftEntries.discardMedia('d1');
      expect(await pending(), ['image:old.png', 'image:kept.png']);

      await DraftEntries.sweepOnStart([
        entry('e1', images: ['kept.png']),
      ]);

      expect(orphan.existsSync(), isFalse);
      expect(kept.existsSync(), isTrue);
      expect(await pending(), isEmpty);
    });

    test('a malformed pending value is dropped', () async {
      SharedPreferences.setMockInitialValues({
        'rantPendingMedia': ['nonsense', 'doc:x.pdf', '|image:x.png'],
      });
      await DraftEntries.sweepOnStart(const []);
      expect(await pending(), isEmpty);
    });
  });

  group('Controller with drafts', () {
    late _Entries controller;
    late _Sync sync;

    setUp(() async {
      Hive.init(tempDir.path);
      Hive.registerAdapter(JournalModelAdapter(), override: true);
      Hive.registerAdapter(AppDataAdapter(), override: true);
      journalBox = await Hive.openBox<JournalModel>('journal');
      appDataBox = await Hive.openBox<AppData>('AppData');
      await journalBox.put('a', entry('a'));
      sync = Get.put<SyncService>(_Sync()) as _Sync;
      controller = Get.put<JournalEntriesController>(_Entries()) as _Entries;
    });

    tearDown(() async {
      Get.delete<JournalEntriesController>(force: true);
      Get.reset();
      allJournalEntries.clear();
      journalEntriesList.clear();
      privateEntriesList.clear();
      compiledJournalEntriesList.clear();
      await Hive.deleteFromDisk();
      await Hive.close();
    });

    test('saving a draft stays in memory: no Hive, no sync', () async {
      final draft = entry('d1');
      DraftEntries.start(draft);
      final revision = entryRevision.value;

      draft.json = '[{"insert":"so annoyed\\n"}]';
      await controller.saveEntriesToLocalStorage(draft);
      await pumpEventQueue();

      expect(journalBox.containsKey('d1'), isFalse);
      expect(journalBox.keys, ['a']);
      expect(sync.scheduled, 0);
      expect(DraftEntries.get('d1')!.json, '[{"insert":"so annoyed\\n"}]');
      expect(entryRevision.value, revision + 1);
      expect(allJournalEntries.map((e) => e.id), ['a']);
      expect(findEntry('d1')?.id, 'd1');
    });

    test(
      'a normal save still writes Hive, bumps updatedAt and syncs',
      () async {
        final normal = findEntry('a')!;
        final before = DateTime.now();
        normal.json = '[{"insert":"edited\\n"}]';
        await controller.saveEntriesToLocalStorage(normal);
        await pumpEventQueue();

        expect(journalBox.get('a')!.json, '[{"insert":"edited\\n"}]');
        expect(journalBox.get('a')!.updatedAt.isBefore(before), isFalse);
        expect(sync.scheduled, 1);

        await controller.saveEntriesToLocalStorage(entry('b'));
        await pumpEventQueue();
        expect(journalBox.containsKey('b'), isTrue);
        expect(allJournalEntries.map((e) => e.id).toSet(), {'a', 'b'});
        expect(sync.scheduled, 2);
      },
    );

    test(
      'removeMediaFromEntry on a draft deletes the file in memory',
      () async {
        final file = makeMedia('images', 'x.png');
        final draft = entry('d1', images: ['x.png', 'y.png']);
        DraftEntries.start(draft);
        final revision = entryRevision.value;

        await controller.removeMediaFromEntry(
          entryId: 'd1',
          mediaList: [
            {MediaType.image: 'x.png'},
          ],
        );

        expect(file.existsSync(), isFalse);
        expect(DraftEntries.get('d1')!.images, ['y.png']);
        expect(entryRevision.value, greaterThan(revision));
        expect(journalBox.containsKey('d1'), isFalse);
        expect(sync.scheduled, 0);
      },
    );

    test('let go leaves nothing behind', () async {
      final draft = entry('d1');
      DraftEntries.start(draft);
      final image = makeMedia('images', 'rant.png');
      final audio = makeMedia('audio', 'rant.m4a');
      await DraftEntries.trackMedia('d1', MediaType.image, 'rant.png');
      await DraftEntries.trackMedia('d1', MediaType.audio, 'rant.m4a');
      draft
        ..images = ['rant.png']
        ..audio = ['rant.m4a']
        ..json = '[{"insert":"ugh\\n"}]';
      await controller.saveEntriesToLocalStorage(draft);

      await controller.deleteEntry(id: 'd1');
      await pumpEventQueue();

      expect(DraftEntries.isDraft('d1'), isFalse);
      expect(findEntry('d1'), isNull);
      expect(journalBox.keys, ['a']);
      expect(image.existsSync(), isFalse);
      expect(audio.existsSync(), isFalse);
      expect(await pending(), isEmpty);
      expect(sync.scheduled, 0);
    });
  });
}
