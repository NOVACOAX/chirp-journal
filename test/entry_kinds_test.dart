import 'dart:async';
import 'dart:io';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';

/// The real controller on a real Hive box, without the start-up work that
/// needs the rest of the app (app data controller, notifications, sync).
/// Rebuilds the lists on box changes, as the real one does.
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

void main() {
  group('JournalModel kinds', () {
    test('kind getters', () {
      expect(JournalModel(kind: 'rant').isRant, isTrue);
      expect(JournalModel(kind: 'rant').isTea, isFalse);
      expect(JournalModel(kind: 'tea').isTea, isTrue);
      expect(JournalModel().isRant, isFalse);
      expect(JournalModel().isTea, isFalse);
    });

    test('unknown kinds are kept and read as normal', () {
      final entry = JournalModel(kind: 'diary');
      expect(entry.kind, 'diary');
      expect(entry.isRant, isFalse);
      expect(entry.isTea, isFalse);
      expect(JournalModel.fromJson(entry.toJson()).kind, 'diary');
    });

    test('isPrivate follows privacyLevel', () {
      expect(JournalModel().isPrivate, isFalse);
      expect(JournalModel(privacyLevel: 1).isPrivate, isTrue);
      expect(JournalModel(privacyLevel: 2).isPrivate, isTrue);
    });

    test('people is never null and is growable', () {
      final entry = JournalModel();
      expect(entry.people, isEmpty);
      entry.people.add('Sam');
      expect(entry.people, ['Sam']);
    });

    test('fromJson and fromMap keep kind and people', () {
      final original = JournalModel(
        id: 'e1',
        timestamp: DateTime(2024, 5, 6),
        kind: 'tea',
        people: ['Sam'],
      );
      final fromJson = JournalModel.fromJson(original.toJson());
      expect(fromJson.kind, 'tea');
      expect(fromJson.people, ['Sam']);
      final fromMap = JournalModel.fromMap(original.toMap());
      expect(fromMap.kind, 'tea');
      expect(fromMap.people, ['Sam']);
    });

    test('a missing kind and people read as normal and empty', () {
      final entry = JournalModel.fromJson({'id': 'e1'});
      expect(entry.kind, isNull);
      expect(entry.people, isEmpty);
      expect(JournalModel.fromMap({'id': 'e1'}).people, isEmpty);
    });

    test('markDeleted drops kind and people', () {
      final entry = JournalModel(id: 'e1', kind: 'tea', people: ['Sam'])
        ..markDeleted(DateTime(2025));
      expect(entry.kind, isNull);
      expect(entry.people, isEmpty);
    });
  });

  group('Entry lists', () {
    late Directory tempDir;
    late _Entries controller;

    JournalModel entry(String id, int day, {int privacy = 0, String? label}) =>
        JournalModel(
          id: id,
          json: '[{"insert":"$id\\n"}]',
          timestamp: DateTime(2026, 12, day, 9),
          privacyLevel: privacy,
          labels: label == null ? [] : [label],
        );

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('entry_kinds_test');
      Hive.init(tempDir.path);
      Hive.registerAdapter(JournalModelAdapter(), override: true);
      Hive.registerAdapter(AppDataAdapter(), override: true);
      journalBox = await Hive.openBox<JournalModel>('journal');
      appDataBox = await Hive.openBox<AppData>('AppData');
      appData.value = AppData();
      await journalBox.putAll({
        'a': entry('a', 1, label: 'shared'),
        'b': entry('b', 2, label: 'shared'),
        'p': entry('p', 3, privacy: 1, label: 'secret'),
        'gone': entry('gone', 4)..markDeleted(DateTime(2026, 12, 5)),
      });
      controller = Get.put<JournalEntriesController>(_Entries()) as _Entries;
    });

    tearDown(() async {
      Get.delete<JournalEntriesController>(force: true);
      Get.reset();
      allJournalEntries.clear();
      journalEntriesList.clear();
      compiledJournalEntriesList.clear();
      await Hive.deleteFromDisk();
      await Hive.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('splits live entries into all and visible; waiting ones hidden', () {
      expect(allJournalEntries.map((e) => e.id), ['p', 'b', 'a']);
      expect(journalEntriesList.map((e) => e.id), ['b', 'a']);
      expect(allJournalEntries.where((e) => e.hiddenByVault).map((e) => e.id), [
        'p',
      ]);
    });

    test('findEntry finds private entries but not tombstones', () {
      expect(findEntry('p')?.id, 'p');
      expect(findEntry('a')?.id, 'a');
      expect(findEntry('gone'), isNull);
      expect(findEntry('missing'), isNull);
    });

    test('labels used only by a private entry stay out of the drawer', () {
      final labels = compiledJournalEntriesList
          .where((item) => item['type'] == SearchType.label)
          .map((item) => item['title'])
          .toList();
      expect(labels, ['shared']);
      expect(
        compiledJournalEntriesList.expand((item) => item['entryId'] as List),
        isNot(contains('p')),
      );
    });

    test('a rebuild bumps entryRevision', () {
      final before = entryRevision.value;
      controller.updateJournalEntriesList();
      expect(entryRevision.value, before + 1);
    });

    test('saving a private entry keeps it out of the visible list', () async {
      final private = findEntry('p')!;
      private.json = '[{"insert":"edited\\n"}]';
      await controller.saveEntriesToLocalStorage(private);
      await pumpEventQueue();

      expect(journalBox.get('p')!.json, '[{"insert":"edited\\n"}]');
      expect(journalEntriesList.map((e) => e.id), ['b', 'a']);
      expect(allJournalEntries.where((e) => e.hiddenByVault).map((e) => e.id), [
        'p',
      ]);
      expect(findEntry('p')!.json, '[{"insert":"edited\\n"}]');
    });

    test('a new private entry rebuilds the lists on save', () async {
      await controller.saveEntriesToLocalStorage(entry('q', 6, privacy: 1));
      await pumpEventQueue();

      expect(allJournalEntries.map((e) => e.id), ['q', 'p', 'b', 'a']);
      expect(journalEntriesList.map((e) => e.id), ['b', 'a']);
      expect(allJournalEntries.where((e) => e.hiddenByVault).map((e) => e.id), [
        'q',
        'p',
      ]);
    });
  });
}
