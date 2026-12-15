import 'dart:async';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/journal/journal.dart';
import 'package:chirp_journal/screens/journal/journal_page.dart';
import 'package:chirp_journal/screens/map/entry_place_map.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:chirp_journal/widgets/prompts/prompt_header.dart';
import 'package:chirp_journal/widgets/prompts/prompt_suggestion.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/widgets/vault/vault_lock_icon.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/backgrounds/mood_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

const _text = '[{"insert":"Went for a walk.\\n"}]';

/// A timer that never fires.
class _NoTimer implements Timer {
  @override
  void cancel() {}

  @override
  bool get isActive => true;

  @override
  int get tick => 0;
}

/// Records saves instead of writing to Hive.
class _FakeEntries extends JournalEntriesController {
  final saved = <String?>[];

  /// The entries passed to each save, for fields other than the text.
  final savedEntries = <JournalModel>[];

  // Skips the Hive box the real one opens.
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}

  /// Ids passed to [deleteEntry].
  final deleted = <String>[];

  /// Thrown by the next save, as a take-out with a vault file missing.
  Object? failNext;

  @override
  Future<void> saveEntriesToLocalStorage(dynamic entries) async {
    if (failNext case final error?) {
      failNext = null;
      throw error;
    }
    saved.add((entries as JournalModel).json);
    savedEntries.add(entries);
  }

  @override
  Future<void> deleteEntry({required String id}) async => deleted.add(id);
}

void main() {
  late _FakeEntries entries;

  setUp(() {
    KeyboardVisibilityTesting.setVisibilityForTesting(false);
    entries =
        Get.put<JournalEntriesController>(_FakeEntries(), permanent: true)
            as _FakeEntries;
    journalEntriesList.value = [
      JournalModel(id: 'e1', json: _text, timestamp: DateTime(2026, 12, 8, 9)),
    ];
    selectedEntryId.value = '';
    appData.value = AppData();
  });

  tearDown(() {
    Get.reset();
    NewEntries.clearAll();
    journalEntriesList.clear();
    allJournalEntries.clear();
    selectedEntryId.value = '';
  });

  /// Shows the editor for e1 while [open] is true.
  Future<void> show(WidgetTester tester, {required bool open}) async {
    // The fake controller skips the list rebuild, and the editor looks
    // entries up in allJournalEntries.
    if (open) allJournalEntries.assignAll(journalEntriesList);
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: open ? const Journal(entryId: 'e1') : const SizedBox(),
        ),
      ),
    );
    // Lets the editor's speed dial finish its first-frame timer.
    await tester.pump(const Duration(milliseconds: 1));
  }

  group('Place', () {
    testWidgets('shows media added while the entry is open', (tester) async {
      await show(tester, open: true);
      expect(find.text('Show all'), findsNothing);
      journalEntriesList.first.audio = ['added.m4a'];
      entryRevision.value++;
      await tester.pump();
      await tester.pump();
      expect(find.text('Show all'), findsOneWidget);
    });

    testWidgets('shows a place saved while the entry is open', (tester) async {
      await show(tester, open: true);
      expect(find.text('Kew Gardens'), findsNothing);

      // What Places.stampNew does when the fix arrives: changes the entry
      // and saves it, and every save bumps entryRevision.
      journalEntriesList.first
        ..latitude = 51.47
        ..longitude = -0.29
        ..address = 'Kew Gardens';
      entryRevision.value++;
      await tester.pump();

      expect(find.text('Kew Gardens'), findsOneWidget);
    });

    group('map at the bottom', () {
      const fakeMap = Key('fake-entry-map');
      setUp(() {
        EntryPlaceMap.debugMapBuilder = (_, _) => const SizedBox(key: fakeMap);
      });
      tearDown(() => EntryPlaceMap.debugMapBuilder = null);

      Future<void> scroll(WidgetTester tester) async {
        await tester.drag(
          find.byType(SingleChildScrollView).first,
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
      }

      testWidgets('shows only after scrolling an entry with a place', (
        tester,
      ) async {
        journalEntriesList.first
          ..latitude = 51.47
          ..longitude = -0.29;
        await show(tester, open: true);
        expect(find.byKey(fakeMap), findsNothing);

        await scroll(tester);
        expect(find.byKey(fakeMap), findsOneWidget);
      });

      testWidgets('never shows for an entry without a place', (tester) async {
        await show(tester, open: true);
        expect(find.byType(EntryPlaceMap), findsNothing);
        await scroll(tester);
        expect(find.byKey(fakeMap), findsNothing);
      });

      testWidgets('is hidden while typing', (tester) async {
        journalEntriesList.first
          ..latitude = 51.47
          ..longitude = -0.29;
        KeyboardVisibilityTesting.setVisibilityForTesting(true);
        await show(tester, open: true);
        expect(find.byType(EntryPlaceMap), findsNothing);
      });
    });
  });

  group('Journal closing', () {
    testWidgets('does not save an entry that was only looked at', (
      tester,
    ) async {
      await show(tester, open: true);
      await show(tester, open: false);
      expect(entries.saved, isEmpty);
    });

    testWidgets('saves an edit', (tester) async {
      await show(tester, open: true);
      tester
          .widget<QuillEditor>(find.byType(QuillEditor))
          .controller
          .document
          .insert(0, 'Rain. ');
      await tester.pump(const Duration(milliseconds: 1));
      await show(tester, open: false);
      expect(entries.saved, ['[{"insert":"Rain. Went for a walk.\\n"}]']);
    });

    testWidgets('saves a new entry when the app goes to the background', (
      tester,
    ) async {
      journalEntriesList[0] = JournalModel(
        id: 'e1',
        timestamp: DateTime(2026, 12, 9, 9),
      );
      NewEntries.mark('e1');
      await show(tester, open: true);
      final controller = tester
          .widget<QuillEditor>(find.byType(QuillEditor))
          .controller;
      // Typed bit by bit: the first letters save, the rest must too.
      controller.replaceText(0, 0, 'Half', null);
      await tester.pump();
      controller.replaceText(4, 0, ' a thought', null);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      expect(entries.saved.last, '[{"insert":"Half a thought\\n"}]');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });

    testWidgets('saves shortly after typing stops, mid-word', (tester) async {
      journalEntriesList[0].json = '[{"insert":"Went for a walk\\n"}]';
      await show(tester, open: true);
      tester
          .widget<QuillEditor>(find.byType(QuillEditor))
          .controller
          .replaceText(0, 0, 'Sun', null);
      await tester.pump();
      expect(entries.saved, isEmpty);
      await tester.pump(const Duration(seconds: 2));
      expect(entries.saved, ['[{"insert":"SunWent for a walk\\n"}]']);
    });

    testWidgets('forgets that the entry is new', (tester) async {
      NewEntries.mark('e1');
      await show(tester, open: true);
      expect(NewEntries.isNew('e1'), isTrue);
      await show(tester, open: false);
      expect(NewEntries.isNew('e1'), isFalse);
    });
  });

  group('Empty new entries', () {
    /// Makes e1 an entry created this session with nothing in it.
    void blank() {
      journalEntriesList[0] = JournalModel(
        id: 'e1',
        timestamp: DateTime(2026, 12, 9, 9),
      );
      NewEntries.mark('e1');
    }

    testWidgets('a new entry with only a prompt is not kept', (tester) async {
      blank();
      journalEntriesList[0].promptId = 'gratitude-01';
      await show(tester, open: true);
      await show(tester, open: false);
      expect(entries.deleted, ['e1']);
    });

    testWidgets('a new entry with nothing in it is not kept', (tester) async {
      blank();
      await show(tester, open: true);
      await show(tester, open: false);
      expect(entries.deleted, ['e1']);
    });

    testWidgets('a new entry with only a mood is kept', (tester) async {
      blank();
      journalEntriesList[0].mood = 2;
      await show(tester, open: true);
      await show(tester, open: false);
      expect(entries.deleted, isEmpty);
    });

    testWidgets('a new entry with only feelings is kept', (tester) async {
      blank();
      journalEntriesList[0].feelings = ['calm'];
      await show(tester, open: true);
      await show(tester, open: false);
      expect(entries.deleted, isEmpty);
    });

    testWidgets('a new entry with only people is kept', (tester) async {
      blank();
      journalEntriesList[0].people = ['Sam'];
      await show(tester, open: true);
      await show(tester, open: false);
      expect(entries.deleted, isEmpty);
      expect(isBlankEntry(journalEntriesList[0]), isFalse);
    });

    testWidgets('a new entry with text is kept', (tester) async {
      blank();
      await show(tester, open: true);
      tester
          .widget<QuillEditor>(find.byType(QuillEditor))
          .controller
          .replaceText(0, 0, 'Hello', null);
      await tester.pump();
      await show(tester, open: false);
      expect(entries.deleted, isEmpty);
    });

    testWidgets('not kept after the mood prompt has been shown', (
      tester,
    ) async {
      blank();
      await show(tester, open: true);
      // The mood prompt forgets the entry is new before it closes.
      NewEntries.clear('e1');
      await show(tester, open: false);
      expect(entries.deleted, ['e1']);
    });

    testWidgets('an older entry left empty is kept', (tester) async {
      journalEntriesList[0] = JournalModel(
        id: 'e1',
        timestamp: DateTime(2026, 12, 9, 9),
      );
      await show(tester, open: true);
      await show(tester, open: false);
      expect(entries.deleted, isEmpty);
    });

    testWidgets('kept while it is still selected (layout change)', (
      tester,
    ) async {
      blank();
      selectedEntryId.value = 'e1';
      await show(tester, open: true);
      await show(tester, open: false);
      expect(entries.deleted, isEmpty);
    });

    testWidgets('kept when openEntry moves it into a route', (tester) async {
      blank();
      NewEntries.reopening('e1');
      await show(tester, open: true);
      await show(tester, open: false);
      expect(entries.deleted, isEmpty);
    });
  });

  group('Vault', () {
    Finder menu() => find.byWidgetPredicate((w) => w is PopupMenuButton);

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(menu());
      await settle(tester);
    }

    /// A vault service whose vault exists ([state]) without a key.
    VaultService vaultIn(VaultState state) {
      final vault = VaultService()..state.value = state;
      VaultService.instance = vault;
      return vault;
    }

    tearDown(() => VaultService.instance = VaultService());

    /// Lets a Get snackbar show, wait and leave.
    Future<void> snackbarGone(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    Future<void> showTwoPane(WidgetTester tester) async {
      allJournalEntries.assignAll(journalEntriesList);
      selectedEntryId.value = 'e1';
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: Obx(
              () => selectedEntryId.value.isEmpty
                  ? const Text('no entry')
                  : const Journal(entryId: 'e1', isTwoPane: true),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }

    testWidgets('typing in the editor counts as a touch for the idle lock', (
      tester,
    ) async {
      final vault = vaultIn(VaultState.unlocked);
      final started = <Duration>[];
      vault.startTimer = (d, f) {
        started.add(d);
        return _NoTimer();
      };
      await show(tester, open: true);
      tester
          .widget<QuillEditor>(find.byType(QuillEditor))
          .controller
          .replaceText(0, 0, 'Sun', null);
      await tester.pump();
      expect(started, isNotEmpty);
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets(
      'Move to vault hides the entry and closes the two-pane editor without '
      'asking for a PIN',
      (tester) async {
        vaultIn(VaultState.locked);
        await showTwoPane(tester);
        await openMenu(tester);
        expect(find.text('Take out of vault'), findsNothing);
        await tester.tap(find.text('Move to vault'));
        await settle(tester);
        expect(entries.savedEntries.last.privacyLevel, 1);
        expect(selectedEntryId.value, '');
        expect(find.text('no entry'), findsOneWidget);
        expect(find.text('Unlock your vault'), findsNothing);
        expect(find.text('Moved to the vault'), findsOneWidget);
        await snackbarGone(tester);
      },
    );

    testWidgets('Move to vault with no vault opens setup; cancelling changes '
        'nothing', (tester) async {
      vaultIn(VaultState.none);
      await showTwoPane(tester);
      await openMenu(tester);
      await tester.tap(find.text('Move to vault'));
      await settle(tester);
      expect(find.text('Choose a PIN'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      expect(entries.savedEntries, isEmpty);
      expect(journalEntriesList.first.privacyLevel, 0);
      expect(selectedEntryId.value, 'e1');
    });

    testWidgets('Take out of vault puts it back on Home', (tester) async {
      vaultIn(VaultState.unlocked);
      journalEntriesList.first.privacyLevel = 2;
      await showTwoPane(tester);
      await openMenu(tester);
      expect(find.text('Move to vault'), findsNothing);
      await tester.tap(find.text('Take out of vault'));
      await settle(tester);
      expect(entries.savedEntries.last.privacyLevel, 0);
      expect(selectedEntryId.value, 'e1');
      expect(find.text('Back in your journal'), findsOneWidget);
      await snackbarGone(tester);
    });

    testWidgets('a take-out that fails leaves the entry in the vault and says '
        'so', (tester) async {
      vaultIn(VaultState.unlocked);
      journalEntriesList.first.privacyLevel = 2;
      await showTwoPane(tester);
      await openMenu(tester);
      entries.failNext = StateError('Vault copy of p.jpg is missing');
      await tester.tap(find.text('Take out of vault'));
      await settle(tester);
      expect(journalEntriesList.first.privacyLevel, 2);
      expect(find.text('Back in your journal'), findsNothing);
      expect(
        find.textContaining("Couldn't take it out of the vault"),
        findsOneWidget,
      );
      await snackbarGone(tester);
    });

    testWidgets('the editor shows a lock for a vault entry', (tester) async {
      vaultIn(VaultState.unlocked);
      journalEntriesList.first.privacyLevel = 2;
      await show(tester, open: true);
      expect(find.byType(VaultLockIcon), findsOneWidget);
    });

    testWidgets('no lock for an entry outside the vault', (tester) async {
      await show(tester, open: true);
      expect(find.byType(VaultLockIcon), findsNothing);
    });

    testWidgets('clips are not offered Move to vault', (tester) async {
      vaultIn(VaultState.locked);
      journalEntriesList.first.kind = 'clip';
      await show(tester, open: true);
      await openMenu(tester);
      expect(find.text('Move to vault'), findsNothing);
    });

    testWidgets('the editor tells the vault it is open, so locking can '
        'close it', (tester) async {
      final vault = vaultIn(VaultState.unlocked);
      await show(tester, open: true);
      expect(vault.openEditors, {'e1'});
      await show(tester, open: false);
      expect(vault.openEditors, isEmpty);
    });
  });

  group('Mood background', () {
    Finder painted() => find.byKey(moodBackgroundPaintKey);
    Finder menu() => find.byWidgetPredicate((w) => w is PopupMenuButton);

    /// Lets a menu or sheet finish animating. Nib loops forever, so
    /// pumpAndSettle would never return.
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> openMenu(WidgetTester tester) async {
      await tester.tap(menu());
      await settle(tester);
    }

    testWidgets('shows behind the editor', (tester) async {
      journalEntriesList[0].mood = 4;
      await show(tester, open: true);
      expect(find.byType(MoodBackground), findsOneWidget);
      expect(painted(), findsOneWidget);
    });

    testWidgets('follows a mood picked in the editor', (tester) async {
      await show(tester, open: true);
      expect(painted(), findsNothing);

      await tester.tap(find.byTooltip('Add a mood'));
      await settle(tester);
      await tester.tap(find.text('Bad'));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await settle(tester);

      expect(painted(), findsOneWidget);
    });

    testWidgets('can be hidden and shown from the menu', (tester) async {
      journalEntriesList[0].mood = 4;
      await show(tester, open: true);

      await openMenu(tester);
      await tester.tap(find.text('Hide background'));
      await settle(tester);
      expect(entries.savedEntries.last.backgroundId, 'none');
      expect(painted(), findsNothing);

      await openMenu(tester);
      await tester.tap(find.text('Show background'));
      await settle(tester);
      expect(entries.savedEntries.last.backgroundId, isNull);
      expect(painted(), findsOneWidget);
    });

    testWidgets('menu item is hidden when the setting is off', (tester) async {
      appData.value.moodBackgrounds = false;
      journalEntriesList[0]
        ..mood = 4
        ..backgroundId = 'none';
      await show(tester, open: true);

      await openMenu(tester);
      expect(find.text('Hide background'), findsNothing);
      expect(find.text('Show background'), findsNothing);
      expect(journalEntriesList[0].backgroundId, 'none');
    });
  });

  group('Prompts', () {
    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    /// Makes e1 a brand-new, empty entry.
    void blank() {
      journalEntriesList[0] = JournalModel(
        id: 'e1',
        timestamp: DateTime(2026, 12, 9, 9),
      );
      NewEntries.mark('e1');
    }

    String shownText(WidgetTester tester) {
      final suggestion = tester.widget<PromptSuggestion>(
        find.byType(PromptSuggestion),
      );
      return suggestion.prompt.text;
    }

    testWidgets('suggests a prompt on a new empty entry', (tester) async {
      blank();
      await show(tester, open: true);
      expect(find.byType(PromptSuggestion), findsOneWidget);
    });

    testWidgets('no suggestion on a re-opened entry', (tester) async {
      // Created before this session, so not marked new.
      journalEntriesList[0] = JournalModel(
        id: 'e1',
        timestamp: DateTime(2026, 12, 9, 9),
      );
      await show(tester, open: true);
      expect(find.byType(PromptSuggestion), findsNothing);
    });

    testWidgets('suggestion stays after picking a mood', (tester) async {
      blank();
      await show(tester, open: true);
      await tester.tap(find.byTooltip('Add a mood'));
      await settle(tester);
      await tester.tap(find.text('Bad'));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await settle(tester);
      expect(find.byType(PromptSuggestion), findsOneWidget);
    });

    testWidgets('no suggestion when that day already has an entry', (
      tester,
    ) async {
      blank();
      journalEntriesList.add(
        JournalModel(
          id: 'e0',
          json: _text,
          timestamp: DateTime(2026, 12, 9, 8),
        ),
      );
      await show(tester, open: true);
      expect(find.byType(PromptSuggestion), findsNothing);
    });

    testWidgets('an entry on another day does not stop the suggestion', (
      tester,
    ) async {
      blank();
      journalEntriesList.add(
        JournalModel(
          id: 'e0',
          json: _text,
          timestamp: DateTime(2026, 12, 8, 8),
        ),
      );
      await show(tester, open: true);
      expect(find.byType(PromptSuggestion), findsOneWidget);
    });

    testWidgets('a deleted entry that day does not stop the suggestion', (
      tester,
    ) async {
      blank();
      journalEntriesList.add(
        JournalModel(id: 'e0', json: _text, timestamp: DateTime(2026, 12, 9, 8))
          ..deletedAt = DateTime(2026, 12, 9, 8, 30),
      );
      await show(tester, open: true);
      expect(find.byType(PromptSuggestion), findsOneWidget);
    });

    testWidgets('no suggestion once there is text', (tester) async {
      NewEntries.mark('e1');
      await show(tester, open: true);
      expect(find.byType(PromptSuggestion), findsNothing);
    });

    testWidgets('typing hides the suggestion', (tester) async {
      blank();
      await show(tester, open: true);
      // Typing goes through the controller, which tells the editor.
      tester
          .widget<QuillEditor>(find.byType(QuillEditor))
          .controller
          .replaceText(0, 0, 'Hello', null);
      await settle(tester);
      expect(find.byType(PromptSuggestion), findsNothing);
    });

    testWidgets('shuffle shows another prompt', (tester) async {
      blank();
      await show(tester, open: true);
      final before = shownText(tester);
      await tester.tap(find.byTooltip('Another prompt'));
      await settle(tester);
      expect(shownText(tester), isNot(before));
    });

    testWidgets('use this sets the prompt and shows the header', (
      tester,
    ) async {
      blank();
      await show(tester, open: true);
      final text = shownText(tester);
      await tester.tap(find.text('Use this'));
      await settle(tester);
      expect(promptById(entries.savedEntries.last.promptId)?.text, text);
      expect(find.byType(PromptHeader), findsOneWidget);
      expect(find.byType(PromptSuggestion), findsNothing);
    });

    testWidgets('header for a known prompt; remove clears it', (tester) async {
      journalEntriesList[0].promptId = 'gratitude-01';
      await show(tester, open: true);
      expect(find.text(promptById('gratitude-01')!.text), findsOneWidget);
      await tester.tap(find.byTooltip('Remove prompt'));
      await settle(tester);
      expect(entries.savedEntries.last.promptId, isNull);
      expect(find.byType(PromptHeader), findsNothing);
    });

    testWidgets('undo brings a removed prompt back', (tester) async {
      journalEntriesList[0].promptId = 'gratitude-01';
      await show(tester, open: true);
      await tester.tap(find.byTooltip('Remove prompt'));
      await settle(tester);
      await tester.tap(find.text('Undo'));
      await settle(tester);
      expect(entries.savedEntries.last.promptId, 'gratitude-01');
      expect(find.byType(PromptHeader), findsOneWidget);
    });

    testWidgets('unknown prompt shows nothing and is kept', (tester) async {
      journalEntriesList[0].promptId = 'future-99';
      await show(tester, open: true);
      expect(find.byType(PromptHeader), findsNothing);
      await show(tester, open: false);
      expect(journalEntriesList[0].promptId, 'future-99');
    });
  });

  group('Drafts', () {
    /// Shows the editor for an empty rant draft d1 while [open] is true.
    Future<void> showDraft(
      WidgetTester tester, {
      required bool open,
      VoidCallback? onDone,
    }) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: open
                ? Journal(
                    key: const ValueKey('d1'),
                    entryId: 'd1',
                    onDone: onDone,
                  )
                : const SizedBox(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }

    setUp(() {
      DraftEntries.start(
        JournalModel(
          id: 'd1',
          timestamp: DateTime(2026, 12, 9, 9),
          kind: 'rant',
        ),
      );
    });

    tearDown(DraftEntries.reset);

    testWidgets('no prompt suggestion, even on a new blank draft', (
      tester,
    ) async {
      NewEntries.mark('d1');
      await showDraft(tester, open: true);
      expect(find.byType(PromptSuggestion), findsNothing);
    });

    testWidgets('closing never throws a draft away', (tester) async {
      NewEntries.mark('d1');
      await showDraft(tester, open: true);
      await showDraft(tester, open: false);
      expect(entries.deleted, isEmpty);
      expect(DraftEntries.isDraft('d1'), isTrue);
    });

    testWidgets('a draft with media but no text is not thrown away', (
      tester,
    ) async {
      NewEntries.mark('d1');
      DraftEntries.get('d1')!.images = ['x.png'];
      await showDraft(tester, open: true);
      await showDraft(tester, open: false);
      expect(entries.deleted, isEmpty);
    });

    testWidgets('typing keeps the draft text current in memory', (
      tester,
    ) async {
      await showDraft(tester, open: true);
      tester
          .widget<QuillEditor>(find.byType(QuillEditor))
          .controller
          .replaceText(0, 0, 'So cross', null);
      await tester.pump();
      tester
          .widget<QuillEditor>(find.byType(QuillEditor))
          .controller
          .replaceText(8, 0, ' today', null);
      await tester.pump();
      expect(DraftEntries.get('d1')!.json, contains('So cross today'));
    });

    testWidgets('Done shows only when asked for, and calls back', (
      tester,
    ) async {
      await show(tester, open: true);
      expect(find.text('Done'), findsNothing);

      var done = 0;
      await showDraft(tester, open: true, onDone: () => done++);
      await tester.tap(find.text('Done'));
      expect(done, 1);
    });

    testWidgets('once the draft is taken, closing saves nothing', (
      tester,
    ) async {
      await showDraft(tester, open: true);
      final controller = tester
          .widget<QuillEditor>(find.byType(QuillEditor))
          .controller;
      controller.replaceText(0, 0, 'Gone', null);
      await tester.pump();
      entries.saved.clear();
      DraftEntries.take('d1');
      // Something changes the text after the rant page took the draft.
      controller.replaceText(4, 0, ' now', null);
      await showDraft(tester, open: false);
      expect(entries.saved, isEmpty);
      expect(entries.deleted, isEmpty);
    });

    testWidgets('the menu leaves out pin, private and delete', (tester) async {
      await showDraft(tester, open: true);
      await tester.tap(find.byWidgetPredicate((w) => w is PopupMenuButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('Pin to top'), findsNothing);
      expect(find.text('Make private'), findsNothing);
      expect(find.text('Delete entry'), findsNothing);
      expect(find.text('Change date'), findsOneWidget);
    });
  });

  group('openEntry', () {
    testWidgets('closes the selected entry first, so its save lands before the '
        'route reads it', (tester) async {
      final events = <String>[];
      selectedEntryId.value = 'e1';
      await tester.pumpWidget(
        GetMaterialApp(
          getPages: [
            GetPage(
              name: RouteClass.journal,
              page: () => _Probe(onInit: () => events.add('route opened')),
            ),
          ],
          home: Obx(
            () => selectedEntryId.value.isEmpty
                ? const SizedBox()
                : _Probe(
                    key: ValueKey(selectedEntryId.value),
                    onDispose: () => events.add('pane saved'),
                  ),
          ),
        ),
      );

      openEntry('e1');
      await tester.pumpAndSettle();
      expect(selectedEntryId.value, '');
      expect(events, ['pane saved', 'route opened']);
    });

    testWidgets('marks the entry it moves as reopening', (tester) async {
      selectedEntryId.value = 'e1';
      await tester.pumpWidget(
        GetMaterialApp(
          getPages: [
            GetPage(name: RouteClass.journal, page: () => const SizedBox()),
          ],
          home: const SizedBox(),
        ),
      );
      openEntry('e1');
      await tester.pumpAndSettle();
      expect(NewEntries.takeReopening('e1'), isTrue);
      expect(NewEntries.takeReopening('e1'), isFalse);
    });

    testWidgets('leaves a different selection alone', (tester) async {
      selectedEntryId.value = 'other';
      await tester.pumpWidget(
        GetMaterialApp(
          getPages: [
            GetPage(name: RouteClass.journal, page: () => const SizedBox()),
          ],
          home: const SizedBox(),
        ),
      );
      openEntry('e1');
      await tester.pumpAndSettle();
      expect(selectedEntryId.value, 'other');
    });
  });
}

class _Probe extends StatefulWidget {
  final VoidCallback? onInit;
  final VoidCallback? onDispose;

  const _Probe({super.key, this.onInit, this.onDispose});

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.onInit?.call();
  }

  @override
  void dispose() {
    widget.onDispose?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
