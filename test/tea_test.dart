import 'dart:async';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/journal/journal.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/tea.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/new_entry_sheet.dart';
import 'package:chirp_journal/widgets/people_chips.dart';
import 'package:flutter/material.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

const _text = '[{"insert":"Sam told me.\\n"}]';

/// Records saves instead of writing to Hive.
class _FakeEntries extends JournalEntriesController {
  final saved = <JournalModel>[];

  /// privacyLevel at the time of each save.
  final savedPrivacy = <int>[];

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}

  @override
  Future<void> saveEntriesToLocalStorage(dynamic entries) async {
    final entry = entries as JournalModel;
    if (entry.id != null && DraftEntries.isDraft(entry.id!)) {
      DraftEntries.update(entry);
      return;
    }
    saved.add(entry);
    savedPrivacy.add(entry.privacyLevel);
    if (!allJournalEntries.any((e) => e.id == entry.id)) {
      allJournalEntries.add(entry);
    }
  }

  @override
  Future<void> deleteEntry({required String id}) async {}
}

/// Runs [body], ignoring errors from analytics, which needs Firebase.
Future<T> withoutAnalytics<T>(Future<T> Function() body) {
  final done = Completer<T>();
  runZonedGuarded(() async => done.complete(await body()), (e, _) {
    if (!'$e'.contains('Firebase') && !'$e'.contains('firebase')) throw e;
  });
  return done.future;
}

/// Lines of [d] as (text, header level) pairs.
List<(String, int?)> _lines(Document d) => [
  for (final node in d.root.children)
    if (node is Line)
      (
        node.toPlainText().replaceAll('\n', ''),
        node.style.attributes[Attribute.header.key]?.value as int?,
      ),
];

void main() {
  late _FakeEntries entries;

  setUp(() {
    KeyboardVisibilityTesting.setVisibilityForTesting(false);
    entries =
        Get.put<JournalEntriesController>(_FakeEntries(), permanent: true)
            as _FakeEntries;
    selectedEntryId.value = '';
    appData.value = AppData();
    resetTeaAnswers();
    // * A vault exists, locked, unless a test says otherwise.
    VaultService.instance = VaultService()..state.value = VaultState.locked;
  });

  /// Lets a Get snackbar show, wait and leave.
  Future<void> snackbarGone(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  tearDown(() {
    VaultService.instance = VaultService();
    Get.reset();
    NewEntries.clearAll();
    DraftEntries.reset();
    journalEntriesList.clear();
    allJournalEntries.clear();
    selectedEntryId.value = '';
  });

  group('addTeaUpdate', () {
    final now = DateTime(2026, 12, 12, 14, 5);

    test('adds a dated heading at the end, cursor on a new line under it', () {
      final c = QuillController.basic();
      c.document = Document()..insert(0, 'Sam told me.');
      addTeaUpdate(c, now: now);
      expect(_lines(c.document), [
        ('Sam told me.', null),
        ('Update · 12 Dec 2026', 3),
        ('', null),
      ]);
      expect(
        c.selection,
        TextSelection.collapsed(offset: c.document.length - 1),
      );
    });

    test('adds the time when the last update was the same day', () {
      final c = QuillController.basic();
      c.document = Document()..insert(0, 'Sam told me.');
      addTeaUpdate(c, now: now, lastUpdate: DateTime(2026, 12, 12, 9));
      expect(_lines(c.document)[1], ('Update · 12 Dec 2026, 14:05', 3));
    });

    test('no time when the last update was another day', () {
      final c = QuillController.basic();
      c.document = Document()..insert(0, 'Sam told me.');
      addTeaUpdate(c, now: now, lastUpdate: DateTime(2026, 12, 11, 14, 5));
      expect(_lines(c.document)[1], ('Update · 12 Dec 2026', 3));
    });

    test('on an empty page the heading is the first line', () {
      final c = QuillController.basic();
      addTeaUpdate(c, now: now);
      expect(_lines(c.document), [('Update · 12 Dec 2026', 3), ('', null)]);
      expect(
        c.selection,
        TextSelection.collapsed(offset: c.document.length - 1),
      );
    });

    test('lastTeaUpdate finds the last update heading', () {
      final c = QuillController.basic();
      expect(lastTeaUpdate(c.document), isNull);
      addTeaUpdate(c, now: DateTime(2026, 12, 10, 8));
      c.replaceText(
        c.document.length - 1,
        0,
        'More.',
        const TextSelection.collapsed(offset: 0),
      );
      addTeaUpdate(c, now: now, lastUpdate: DateTime(2026, 12, 12, 9));
      expect(lastTeaUpdate(c.document), DateTime(2026, 12, 12, 14, 5));
    });

    test('a heading without a time reads as that day', () {
      final c = QuillController.basic();
      addTeaUpdate(c, now: DateTime(2026, 12, 10, 8));
      expect(lastTeaUpdate(c.document), DateTime(2026, 12, 10));
    });
  });

  group('people', () {
    test('addPerson trims and keeps order', () {
      expect(addPerson(['Ana'], '  Sam '), ['Ana', 'Sam']);
    });

    test('addPerson ignores blanks and case-insensitive repeats', () {
      final people = addPerson(addPerson([], 'Sam'), 'sam');
      expect(people, ['Sam']);
      expect(addPerson(people, '   '), ['Sam']);
    });

    test('knownPeople lists each name once, skipping deleted entries', () {
      final names = knownPeople([
        JournalModel(id: '1', people: ['Sam', 'Ana']),
        JournalModel(id: '2', people: ['sam', 'Bo']),
        JournalModel(id: '3', people: ['Zed'])..deletedAt = DateTime(2026),
      ]);
      expect(names.toList(), ['Ana', 'Bo', 'Sam']);
    });
  });

  group('createTeaEntry', () {
    test('makes a new private tea entry and selects it', () async {
      appData.value = AppData()..alwaysPrivateTea = false;
      await withoutAnalytics(() => createTeaEntry());
      final tea = entries.saved.single;
      expect(tea.isTea, isTrue);
      expect(tea.privacyLevel, 1);
      expect(NewEntries.isNew(tea.id!), isTrue);
      expect(selectedEntryId.value, tea.id);
    });
  });

  group('leaving a new tea entry', () {
    late JournalModel tea;

    setUp(() {
      tea = JournalModel(
        id: 't1',
        timestamp: DateTime(2026, 12, 9, 9),
        json: _text,
        kind: 'tea',
        privacyLevel: 1,
      );
      allJournalEntries.add(tea);
      NewEntries.mark('t1');
      appData.value = AppData()..askMoodOnNewEntry = false;
    });

    Future<void> leave(WidgetTester tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => askOnLeavingNewEntry(context, 't1'),
                child: const Text('leave'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('leave'));
      await tester.pumpAndSettle();
    }

    testWidgets('Keep it makes it not private', (tester) async {
      await leave(tester);
      expect(find.text('Keep it'), findsOneWidget);
      expect(find.text('Keep it in the vault'), findsOneWidget);
      await tester.tap(find.text('Keep it'));
      await tester.pumpAndSettle();
      expect(tea.privacyLevel, 0);
      expect(entries.savedPrivacy, [0]);
    });

    testWidgets('Keep it in the vault leaves it waiting for the vault', (
      tester,
    ) async {
      await leave(tester);
      await tester.tap(find.text('Keep it in the vault'));
      await tester.pumpAndSettle();
      expect(tea.privacyLevel, 1);
      expect(entries.saved, isEmpty);
    });

    testWidgets('dismissing puts it in the vault and does not ask again', (
      tester,
    ) async {
      await leave(tester);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(tea.privacyLevel, 1);
      expect(find.text('Keep it in the vault'), findsNothing);
      await tester.tap(find.text('leave'));
      await tester.pumpAndSettle();
      expect(find.text('Keep it in the vault'), findsNothing);
    });

    testWidgets('the vault holds it back from sealing while the sheet is up', (
      tester,
    ) async {
      await leave(tester);
      expect(VaultService.instance.isHeld('t1'), isTrue);
      await tester.tap(find.text('Keep it in the vault'));
      await tester.pumpAndSettle();
      expect(VaultService.instance.isHeld('t1'), isFalse);
    });

    testWidgets('no vault: Keep it in the vault opens setup; backing out '
        'keeps it in the journal', (tester) async {
      VaultService.instance = VaultService();
      await leave(tester);
      await tester.tap(find.text('Keep it in the vault'));
      await tester.pumpAndSettle();
      expect(find.text('Choose a PIN'), findsOneWidget);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tea.privacyLevel, 0);
      expect(entries.savedPrivacy, [0]);
      expect(find.text('Kept in your journal'), findsOneWidget);
      await snackbarGone(tester);
    });

    testWidgets('no vault: dismissing opens setup too', (tester) async {
      VaultService.instance = VaultService();
      await leave(tester);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.text('Choose a PIN'), findsOneWidget);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tea.privacyLevel, 0);
      await snackbarGone(tester);
    });

    testWidgets('no sheet with Always put tea in the vault on', (tester) async {
      appData.value = AppData()
        ..askMoodOnNewEntry = false
        ..alwaysPrivateTea = true;
      await leave(tester);
      expect(find.text('Keep it in the vault'), findsNothing);
      expect(tea.privacyLevel, 1);
    });

    testWidgets('Always put tea in the vault with no vault opens setup', (
      tester,
    ) async {
      VaultService.instance = VaultService();
      appData.value = AppData()
        ..askMoodOnNewEntry = false
        ..alwaysPrivateTea = true;
      await leave(tester);
      expect(find.text('Choose a PIN'), findsOneWidget);
      await tester.pageBack();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tea.privacyLevel, 0);
      await snackbarGone(tester);
    });

    testWidgets('no sheet for an empty tea entry', (tester) async {
      tea.json = null;
      await leave(tester);
      expect(find.text('Keep it in the vault'), findsNothing);
    });

    testWidgets('no sheet for a tea entry not made this session', (
      tester,
    ) async {
      NewEntries.clearAll();
      await leave(tester);
      expect(find.text('Keep it in the vault'), findsNothing);
    });

    testWidgets('then asks for a mood when that is on', (tester) async {
      appData.value = AppData()..askMoodOnNewEntry = true;
      await leave(tester);
      await tester.tap(find.text('Keep it in the vault'));
      await tester.pumpAndSettle();
      expect(find.text('Skip'), findsOneWidget);
    });
  });

  group('PeopleChips', () {
    late JournalModel entry;

    setUp(() {
      entry = JournalModel(
        id: 'e1',
        timestamp: DateTime(2026, 12, 9, 9),
        kind: 'tea',
        people: ['Sam'],
      );
      allJournalEntries.addAll([
        entry,
        JournalModel(id: 'e2', people: ['Ana', 'Sam']),
      ]);
    });

    Future<void> show(WidgetTester tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(body: PeopleChips(entry: entry)),
        ),
      );
    }

    testWidgets('deleting a chip removes the person and saves', (tester) async {
      await show(tester);
      expect(find.text('Sam'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove Sam'));
      await tester.pump();
      expect(entry.people, isEmpty);
      expect(entries.saved, [entry]);
      expect(find.text('Sam'), findsNothing);
    });

    testWidgets('+ Add opens a field and saves a typed name', (tester) async {
      await show(tester);
      await tester.tap(find.text('Add'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Bo ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(entry.people, ['Sam', 'Bo']);
      expect(entries.saved, [entry]);
      expect(find.byType(TextField), findsNothing);
    });

    testWidgets('suggests names used before, not ones already added', (
      tester,
    ) async {
      await show(tester);
      await tester.tap(find.text('Add'));
      await tester.pump();
      // Sam is already a chip; Ana is only a suggestion.
      expect(find.text('Sam'), findsOneWidget);
      await tester.tap(find.text('Ana'));
      await tester.pump();
      expect(entry.people, ['Sam', 'Ana']);
    });

    testWidgets('never suggests names from entries hidden by the vault', (
      tester,
    ) async {
      allJournalEntries.addAll([
        JournalModel(id: 'w', people: ['Kit'], privacyLevel: 1),
        JournalModel(id: 's', people: ['Lu'], privacyLevel: 2, sealed: 'v1:x'),
      ]);
      await show(tester);
      await tester.tap(find.text('Add'));
      await tester.pump();
      expect(find.text('Ana'), findsOneWidget);
      expect(find.text('Kit'), findsNothing);
      expect(find.text('Lu'), findsNothing);
    });
  });

  group('editor', () {
    Future<void> open(
      WidgetTester tester,
      JournalModel entry, {
      bool twoPane = false,
    }) async {
      if (!DraftEntries.isDraft(entry.id!)) allJournalEntries.add(entry);
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: Journal(entryId: entry.id!, isTwoPane: twoPane),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }

    JournalModel tea() => JournalModel(
      id: 't1',
      timestamp: DateTime(2026, 12, 9, 9),
      json: _text,
      kind: 'tea',
      privacyLevel: 1,
    );

    testWidgets('a tea entry has Add update and a people row', (tester) async {
      await open(tester, tea());
      expect(find.byTooltip('Add update'), findsOneWidget);
      expect(find.byType(PeopleChips), findsOneWidget);
    });

    testWidgets('a normal entry has neither', (tester) async {
      await open(
        tester,
        JournalModel(id: 'n1', timestamp: DateTime(2026, 12, 9), json: _text),
      );
      expect(find.byTooltip('Add update'), findsNothing);
      expect(find.byType(PeopleChips), findsNothing);
    });

    testWidgets('a rant draft has a people row that saves to the draft', (
      tester,
    ) async {
      final draft = JournalModel(
        id: 'd1',
        timestamp: DateTime(2026, 12, 9),
        kind: 'rant',
      );
      DraftEntries.start(draft);
      await open(tester, draft);
      expect(find.byTooltip('Add update'), findsNothing);
      expect(find.byType(PeopleChips), findsOneWidget);
      await tester.tap(find.text('Add'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Sam');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(DraftEntries.get('d1')!.people, ['Sam']);
      expect(entries.saved, isEmpty);
    });

    testWidgets('Add update adds a heading and saves', (tester) async {
      final entry = tea();
      await open(tester, entry);
      await tester.tap(find.byTooltip('Add update'));
      await tester.pump();
      final doc = tester
          .widget<QuillEditor>(find.byType(QuillEditor))
          .controller
          .document;
      final heading = _lines(doc)[1];
      expect(heading.$1, startsWith('Update · '));
      expect(heading.$2, 3);
      expect(entries.saved, isNotEmpty);
      expect(entry.json, contains('Update · '));
    });

    testWidgets('two-pane: a new tea entry asks in a card first', (
      tester,
    ) async {
      appData.value = AppData()..askMoodOnNewEntry = true;
      NewEntries.mark('t1');
      final entry = tea();
      await open(tester, entry, twoPane: true);
      expect(find.text('Keep it in the vault'), findsOneWidget);
      expect(find.text('How did today feel?'), findsNothing);
      await tester.tap(find.text('Keep it'));
      await tester.pump();
      expect(entry.privacyLevel, 0);
      expect(find.text('Keep it in the vault'), findsNothing);
      expect(find.text('How did today feel?'), findsOneWidget);
    });

    testWidgets('two-pane: tea left unanswered goes to the vault', (
      tester,
    ) async {
      NewEntries.mark('t1');
      final entry = tea();
      await open(tester, entry, twoPane: true);
      await tester.pumpWidget(const SizedBox());
      expect(entry.privacyLevel, 1);
    });

    testWidgets('two-pane: tea left unanswered with no vault is kept in the '
        'journal', (tester) async {
      VaultService.instance = VaultService();
      NewEntries.mark('t1');
      final entry = tea();
      await open(tester, entry, twoPane: true);
      await tester.pumpWidget(const SizedBox());
      expect(entry.privacyLevel, 0);
      expect(entries.savedPrivacy, contains(0));
    });
  });
}
