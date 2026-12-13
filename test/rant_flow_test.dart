import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chirp_journal/config/quick_actions.dart';
import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/rant/rant_page.dart';
import 'package:chirp_journal/screens/top_level_wrapper.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/let_go_log.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/nib_rhymes.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/services/vault/vault_entries.dart';
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/new_entry_sheet.dart';
import 'package:chirp_journal/widgets/prompts/prompt_suggestion.dart';
import 'package:chirp_journal/widgets/rant/let_go_animation.dart';
import 'package:chirp_journal/widgets/rant/rant_choice_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The real controller on an in-memory Hive box, without the start-up work
/// that needs the rest of the app. Rebuilds the lists on box changes, as
/// the real one does.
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

/// A timer that never fires on its own.
class _IdleTimer implements Timer {
  bool _cancelled = false;

  @override
  void cancel() => _cancelled = true;

  @override
  bool get isActive => !_cancelled;

  @override
  int get tick => 0;
}

/// A 1x1 transparent PNG, so the carousel has a real image to show.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

/// Runs [body], ignoring errors from analytics, which needs Firebase.
Future<T> withoutAnalytics<T>(Future<T> Function() body) {
  final done = Completer<T>();
  runZonedGuarded(() async => done.complete(await body()), (e, _) {
    if (!'$e'.contains('Firebase') && !'$e'.contains('firebase')) throw e;
  });
  return done.future;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late _Sync sync;
  var boxCount = 0;

  setUp(() async {
    KeyboardVisibilityTesting.setVisibilityForTesting(false);
    tempDir = Directory.systemTemp.createTempSync('rant_flow_test');
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    // * A vault exists, locked, unless a test says otherwise.
    VaultService.instance = VaultService()..state.value = VaultState.locked;
    Hive.init(tempDir.path);
    Hive.registerAdapter(JournalModelAdapter(), override: true);
    Hive.registerAdapter(AppDataAdapter(), override: true);
    // In memory, so box writes finish inside the widget tests' fake time.
    boxCount++;
    journalBox = await Hive.openBox<JournalModel>(
      'journal_$boxCount',
      bytes: Uint8List(0),
    );
    appDataBox = await Hive.openBox<AppData>(
      'app_data_$boxCount',
      bytes: Uint8List(0),
    );
    appData.value = AppData()
      ..directory = tempDir.path
      ..askMoodOnNewEntry = false;
    DraftEntries.reset();
    await LetGoLog.instance.close();
    sync = Get.put<SyncService>(_Sync()) as _Sync;
    Get.put<JournalEntriesController>(_Entries());
    selectedEntryId.value = '';
  });

  tearDown(() async {
    VaultEntries.close();
    VaultMediaQueue.cancel();
    VaultService.instance = VaultService();
    Get.delete<JournalEntriesController>(force: true);
    Get.reset();
    DraftEntries.reset();
    NewEntries.clearAll();
    await LetGoLog.instance.close();
    allJournalEntries.clear();
    journalEntriesList.clear();
    compiledJournalEntriesList.clear();
    selectedEntryId.value = '';
    await journalBox.close();
    await appDataBox.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Widget app() => GetMaterialApp(
    getPages: [
      GetPage(
        name: RouteClass.rant,
        page: () => RantPage(entryId: Get.arguments as String),
      ),
    ],
    home: const Scaffold(
      body: SizedBox(),
      floatingActionButton: JournalCreationFloatingAction(
        pageType: NewEntryPageType.home,
      ),
    ),
  );

  /// Lets routes, sheets and dialogs finish animating. Nib loops forever,
  /// so pumpAndSettle would never return.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Lets real file work (deleting media) finish, then the fake-time work
  /// waiting on it.
  Future<void> letFilesFinish(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  /// FAB, then Rant: the rant page is up.
  Future<void> openRant(WidgetTester tester) async {
    await tester.pumpWidget(app());
    await tester.tap(find.byType(FloatingActionButton));
    await settle(tester);
    await tester.tap(find.text('Rant'));
    await settle(tester);
    expect(find.byType(RantPage), findsOneWidget);
  }

  Future<void> type(WidgetTester tester, String text) async {
    tester
        .widget<QuillEditor>(find.byType(QuillEditor))
        .controller
        .replaceText(0, 0, text, null);
    await tester.pump();
  }

  Iterable<String> shownRhymes() =>
      nibLetGoRhymes.where((r) => find.text(r).evaluate().isNotEmpty);

  /// Steps through the crumple until Nib's rhyme shows.
  Future<void> untilNib(WidgetTester tester) async {
    for (var i = 0; i < 60 && shownRhymes().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Lets the notification reschedule a save starts run out.
  Future<void> drainTimers(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 3));

  group('Starting', () {
    testWidgets('the FAB offers Entry, Rant and Tea', (tester) async {
      await tester.pumpWidget(app());
      await tester.tap(find.byType(FloatingActionButton));
      await settle(tester);
      expect(find.text('Entry'), findsOneWidget);
      expect(find.text('Rant'), findsOneWidget);
      expect(find.text('Tea'), findsOneWidget);
      expect(find.byIcon(Icons.edit_outlined), findsWidgets);
      expect(find.byIcon(Icons.local_fire_department_outlined), findsOneWidget);
      expect(find.byIcon(Icons.emoji_food_beverage_outlined), findsOneWidget);
      // Nothing is made until a row is picked.
      expect(journalBox.isEmpty, isTrue);
      expect(DraftEntries.isDraft(selectedEntryId.value), isFalse);
    });

    testWidgets('Rant opens a draft that is not stored', (tester) async {
      await openRant(tester);
      final id = tester.widget<RantPage>(find.byType(RantPage)).entryId;
      expect(DraftEntries.isDraft(id), isTrue);
      expect(DraftEntries.get(id)!.kind, 'rant');
      expect(journalBox.isEmpty, isTrue);
      expect(selectedEntryId.value, isEmpty);
    });

    testWidgets('the rant page shows no prompt suggestion', (tester) async {
      await openRant(tester);
      expect(find.byType(PromptSuggestion), findsNothing);
    });

    test('Tea makes a private tea entry and opens it', () async {
      await withoutAnalytics(() => startEntry(NewEntryKind.tea));
      await pumpEventQueue();
      expect(journalBox.length, 1);
      final tea = journalBox.values.single;
      expect(tea.isTea, isTrue);
      expect(tea.privacyLevel, 1);
      expect(NewEntries.isNew(tea.id!), isTrue);
      expect(selectedEntryId.value, tea.id);
    });

    test('app shortcuts end with Rant and Tea', () {
      expect(quickActionItems.map((i) => i.type), [
        quickNewEntry,
        quickNewPhotoEntry,
        quickNewVideoEntry,
        quickNewVoiceEntry,
        quickTodaysClip,
        quickNewRant,
        quickNewTea,
      ]);
      expect(quickActionItems.map((i) => i.localizedTitle), [
        'New entry',
        'Take a photo',
        'Add a video',
        'Record a voice note',
        "Today's second",
        'Rant',
        'Tea',
      ]);
    });
  });

  group('Done', () {
    testWidgets('Let it go stores nothing, logs the time, and Nib rhymes', (
      tester,
    ) async {
      await openRant(tester);
      await type(tester, 'Everything went wrong');
      await tester.tap(find.text('Done'));
      await settle(tester);
      expect(find.text('Keep it'), findsOneWidget);
      expect(find.text('Keep it in the vault'), findsOneWidget);
      await tester.tap(find.text('Let it go'));
      await tester.pump();
      await letFilesFinish(tester);

      expect(journalBox.isEmpty, isTrue);
      expect(LetGoLog.instance.times.length, 1);
      expect(find.byType(LetGoAnimation), findsOneWidget);

      await untilNib(tester);
      expect(shownRhymes(), hasLength(1));

      await tester.tap(find.byType(LetGoAnimation));
      await settle(tester);
      expect(find.byType(RantPage), findsNothing);
      expect(journalBox.isEmpty, isTrue);
      expect(LetGoLog.instance.times.length, 1);
    });

    /// A real vault for uid-1 with PIN 482913, left [locked] or open.
    Future<VaultService> realVault(
      WidgetTester tester, {
      required bool locked,
    }) async {
      final vault = VaultService()
        ..pinIterations = 1000
        ..startTimer = ((_, _) => _IdleTimer());
      VaultService.instance = vault;
      await tester.runAsync(() async {
        await Hive.openBox<dynamic>(
          VaultService.boxName('uid-1'),
          bytes: Uint8List(0),
        );
        await vault.open('uid-1');
        await vault.setUp('482913');
        if (locked) await vault.lock();
      });
      return vault;
    }

    /// Done, then Keep it in the vault, then the page closes.
    Future<JournalModel> keepInVault(WidgetTester tester, String text) async {
      await openRant(tester);
      await type(tester, text);
      await tester.tap(find.text('Done'));
      await settle(tester);
      await tester.tap(find.text('Keep it in the vault'));
      await settle(tester);
      await letFilesFinish(tester);
      expect(find.byType(RantPage), findsNothing);
      return journalBox.values.single;
    }

    testWidgets('Keep it in the vault after a rant leaves it hidden, and '
        'sealed once unlocked', (tester) async {
      final vault = await realVault(tester, locked: true);
      final kept = await keepInVault(tester, 'Still cross about it');
      expect(kept.kind, 'rant');
      expect(kept.privacyLevel, 1);
      expect(kept.json, contains('Still cross about it'));
      expect(DraftEntries.isDraft(kept.id!), isFalse);
      expect(journalEntriesList.map((e) => e.id), isNot(contains(kept.id)));
      expect(LetGoLog.instance.times, isEmpty);

      await tester.runAsync(() => vault.unlockWithPin('482913'));
      await letFilesFinish(tester);
      expect(journalBox.get(kept.id)!.isVaultStub, isTrue);
      expect(journalBox.get(kept.id)!.json, isNull);
      expect(journalEntriesList.map((e) => e.id), contains(kept.id));
      await tester.runAsync(vault.close);
      await drainTimers(tester);
    });

    testWidgets('Keep it in the vault while it is open seals it as the page '
        'closes', (tester) async {
      final vault = await realVault(tester, locked: false);
      final kept = await keepInVault(tester, 'Sealed straight away');
      expect(journalBox.get(kept.id)!.isVaultStub, isTrue);
      expect(
        journalEntriesList.singleWhere((e) => e.id == kept.id).json,
        contains('Sealed straight away'),
      );
      await tester.runAsync(vault.close);
      await drainTimers(tester);
    });

    testWidgets('Keep it in the vault with no vault opens setup; going back '
        'shows the choices again', (tester) async {
      VaultService.instance = VaultService();
      await openRant(tester);
      await type(tester, 'Nowhere to put it');
      await tester.tap(find.text('Done'));
      await settle(tester);
      await tester.tap(find.text('Keep it in the vault'));
      await settle(tester);
      expect(find.text('Choose a PIN'), findsOneWidget);
      await tester.pageBack();
      await settle(tester);
      expect(find.text('Keep it in the vault'), findsOneWidget);
      expect(journalBox.isEmpty, isTrue);
      await tester.tapAt(const Offset(10, 10));
      await settle(tester);
      expect(find.byType(RantPage), findsOneWidget);
    });

    testWidgets('Keep it stores a rant on Home', (tester) async {
      await openRant(tester);
      await type(tester, 'Fine now');
      await tester.tap(find.text('Done'));
      await settle(tester);
      await tester.tap(find.text('Keep it'));
      await settle(tester);

      final kept = journalBox.values.single;
      expect(kept.kind, 'rant');
      expect(kept.privacyLevel, 0);
      expect(journalEntriesList.map((e) => e.id), contains(kept.id));
      expect(find.byType(RantPage), findsNothing);
      await drainTimers(tester);
    });

    testWidgets('Keep asks for a mood when that setting is on', (tester) async {
      appData.value.askMoodOnNewEntry = true;
      await openRant(tester);
      await type(tester, 'Ugh');
      await tester.tap(find.text('Done'));
      await settle(tester);
      await tester.tap(find.text('Keep it'));
      await settle(tester);
      expect(find.text('Skip'), findsOneWidget);
      await tester.tap(find.text('Skip'));
      await settle(tester);
      expect(find.byType(RantPage), findsNothing);
      expect(journalBox.length, 1);
      await drainTimers(tester);
    });

    testWidgets('with Always put rants in the vault, two choices only', (
      tester,
    ) async {
      appData.value.alwaysPrivateRants = true;
      await openRant(tester);
      await type(tester, 'Again');
      await tester.tap(find.text('Done'));
      await settle(tester);
      expect(find.text('Keep it'), findsNothing);
      expect(find.text('Keep it in the vault'), findsNothing);
      expect(find.text('Keep it (in the vault)'), findsOneWidget);
      expect(find.text('Let it go'), findsOneWidget);
      await tester.tap(find.text('Keep it (in the vault)'));
      await settle(tester);
      expect(journalBox.values.single.privacyLevel, 1);
      await drainTimers(tester);
    });

    testWidgets('dismissing the choices keeps writing', (tester) async {
      await openRant(tester);
      await type(tester, 'Hmm');
      await tester.tap(find.text('Done'));
      await settle(tester);
      await tester.tapAt(const Offset(10, 10));
      await settle(tester);
      expect(find.byType(RantPage), findsOneWidget);
      expect(journalBox.isEmpty, isTrue);
      expect(LetGoLog.instance.times, isEmpty);
    });
  });

  group('Back', () {
    testWidgets('an empty rant just closes, nothing logged', (tester) async {
      await openRant(tester);
      await tester.tap(find.byIcon(Icons.arrow_back));
      await settle(tester);
      expect(find.text('Let this rant go?'), findsNothing);
      expect(find.byType(RantPage), findsNothing);
      expect(journalBox.isEmpty, isTrue);
      expect(LetGoLog.instance.times, isEmpty);
      expect(sync.scheduled, 0);
    });

    testWidgets('Keep writing stays on the rant', (tester) async {
      await openRant(tester);
      await type(tester, 'Not done');
      await tester.tap(find.byIcon(Icons.arrow_back));
      await settle(tester);
      expect(find.text('Let this rant go?'), findsOneWidget);
      await tester.tap(find.text('Keep writing'));
      await settle(tester);
      expect(find.byType(RantPage), findsOneWidget);
      expect(LetGoLog.instance.times, isEmpty);
    });

    testWidgets('a rant with only an image asks, and Let it go deletes it', (
      tester,
    ) async {
      final image = File('${tempDir.path}/media/images/rant.png')
        ..createSync(recursive: true)
        ..writeAsBytesSync(_png);
      await openRant(tester);
      final id = tester.widget<RantPage>(find.byType(RantPage)).entryId;

      // As the editor's media button does.
      final draft = DraftEntries.get(id)!;
      await DraftEntries.trackMedia(id, MediaType.image, 'rant.png');
      draft.images = ['rant.png'];
      await JournalEntriesController.instance.saveEntriesToLocalStorage(draft);
      await settle(tester);

      await tester.tap(find.byIcon(Icons.arrow_back));
      await settle(tester);
      expect(find.text('Let this rant go?'), findsOneWidget);
      await tester.tap(find.text('Let it go'));
      await tester.pump();
      await letFilesFinish(tester);

      expect(image.existsSync(), isFalse);
      expect(
        (await SharedPreferences.getInstance()).getStringList(
          DraftEntries.pendingMediaKey,
        ),
        isNull,
      );
      expect(journalBox.isEmpty, isTrue);
      expect(LetGoLog.instance.times.length, 1);

      await untilNib(tester);
      await tester.tap(find.byType(LetGoAnimation));
      await settle(tester);
      expect(find.byType(RantPage), findsNothing);
    });
  });

  group('Choice sheet', () {
    Future<RantChoice?> pick(
      WidgetTester tester, {
      required bool alwaysPrivate,
      required String tap,
    }) async {
      RantChoice? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await showRantChoiceSheet(
                context,
                alwaysPrivate: alwaysPrivate,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tap));
      await tester.pumpAndSettle();
      return picked;
    }

    testWidgets('returns what was picked', (tester) async {
      expect(
        await pick(tester, alwaysPrivate: false, tap: 'Keep it'),
        RantChoice.keep,
      );
      expect(
        await pick(tester, alwaysPrivate: false, tap: 'Keep it in the vault'),
        RantChoice.keepInVault,
      );
      expect(
        await pick(tester, alwaysPrivate: false, tap: 'Let it go'),
        RantChoice.letGo,
      );
      expect(
        await pick(tester, alwaysPrivate: true, tap: 'Keep it (in the vault)'),
        RantChoice.keepInVault,
      );
    });
  });
}
