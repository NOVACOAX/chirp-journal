import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/models/user_model.dart';
import 'package:chirp_journal/screens/journal/journal.dart';
import 'package:chirp_journal/screens/journal/journal_page.dart';
import 'package:chirp_journal/screens/streaks/streak_moment_screen.dart';
import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/let_go_log.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/services/streak_moments.dart';
import 'package:chirp_journal/services/streak_service.dart';
import 'package:chirp_journal/services/sync/sync_backend.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/badges/badge_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sync_engine_test.dart' show FakeBackend;

/// The real controller on an in-memory Hive box, without the start-up work
/// that needs the rest of the app.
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

/// Sync that never runs; [gate] holds [settled] open until completed.
class _Sync extends SyncService {
  Completer<void>? gate;
  int settledCalls = 0;

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}

  @override
  void scheduleSoon() {}

  @override
  Future<void> settled({Duration timeout = const Duration(seconds: 15)}) {
    settledCalls++;
    return gate?.future ?? Future<void>.value();
  }
}

/// The real [SyncService.settled], with sync switched on or off by hand.
class _RealSync extends SyncService {
  _RealSync({required this.on});

  bool on;

  @override
  bool get enabled => on;

  @override
  String get deviceId => 'phone';

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}
}

/// The real sync service (its settings listener included), with sync
/// forced on or off when [on] is set.
class _LiveSync extends SyncService {
  bool? on;

  @override
  bool get enabled => on ?? super.enabled;

  @override
  String get deviceId => 'phone';
}

/// The real sync run against [backend], for Drive only.
class _RunSync extends SyncService {
  _RunSync(this.backend);

  final FakeBackend backend;

  @override
  List<SyncTarget> get enabledTargets => const [SyncTarget.drive];

  @override
  String get deviceId => 'phoneB';

  @override
  String get deviceName => 'Phone B';

  @override
  void scheduleSoon() {}

  @override
  Future<SyncBackend> openBackend(
    SyncTarget target,
    String uid,
    bool interactive,
  ) async => backend;

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}
}

/// Who is signed in, without Firebase.
class _Accounts extends AccountService {
  _Accounts(String uid) {
    account.value = AppAccount(AccountKind.firebase, uid, null);
  }

  @override
  // ignore: must_call_super
  void onClose() {}
}

/// Wednesday 10 March 2027, well after `streakRulesStart`.
DateTime _day(int d, [int hour = 9, int minute = 0]) =>
    DateTime(2027, 3, d, hour, minute);

const _text = '[{"insert":"Something happened\\n"}]';

/// An entry on March [d], made at the time it's dated.
JournalModel _entry(int d) => JournalModel(
  id: '${_day(d).microsecondsSinceEpoch}',
  timestamp: _day(d),
  json: _text,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late _Sync sync;
  final service = StreakService.instance;
  var boxCount = 0;
  var now = _day(10, 10);

  Future<void> put(Iterable<int> days) =>
      journalBox.putAll({for (final d in days) '${_entry(d).id}': _entry(d)});

  setUp(() async {
    KeyboardVisibilityTesting.setVisibilityForTesting(false);
    tempDir = Directory.systemTemp.createTempSync('streak_moment_test');
    SharedPreferences.setMockInitialValues({});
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
    // StreakService.open finds this one already open.
    await Hive.openBox<dynamic>(
      StreakService.boxName('user1'),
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
    now = _day(10, 10);
    service.clock = () => now;
    await service.open('user1');
  });

  tearDown(() async {
    await service.close();
    service.clock = DateTime.now;
    Get.delete<JournalEntriesController>(force: true);
    Get.reset();
    DraftEntries.reset();
    NewEntries.clearAll();
    allJournalEntries.clear();
    journalEntriesList.clear();
    privateEntriesList.clear();
    compiledJournalEntriesList.clear();
    selectedEntryId.value = '';
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  /// The wrapper's pane (an editor while an entry is selected), with the
  /// journal and streak routes.
  Widget app() => GetMaterialApp(
    getPages: [
      GetPage(name: RouteClass.journal, page: () => const JournalPage()),
      GetPage(
        name: RouteClass.streaks,
        page: () => const Scaffold(body: Text('Streak screen')),
      ),
    ],
    home: Scaffold(
      body: Obx(
        () => selectedEntryId.value.isEmpty
            ? const SizedBox()
            : Journal(
                key: ValueKey(selectedEntryId.value),
                entryId: selectedEntryId.value,
                isTwoPane: true,
              ),
      ),
    ),
  );

  /// Lets routes finish animating. Nib loops forever, so pumpAndSettle
  /// would never return.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> baselined() => service.saveMemory(MomentMemory(baselined: true));

  Future<void> resume(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
  }

  Finder moment() => find.byType(StreakMomentScreen);

  /// Taps the button labelled [label], scrolling to it first.
  Future<void> press(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await settle(tester);
  }

  group('open check', () {
    testWidgets('waits for the first sync; a day it brings is not missed', (
      tester,
    ) async {
      await put([4, 5, 6, 7, 8]);
      await baselined();
      sync.gate = Completer<void>();
      await tester.pumpWidget(app());

      unawaited(service.checkOnOpen());
      await settle(tester);
      expect(sync.settledCalls, 1);
      expect(moment(), findsNothing);

      // * Tuesday arrives from the other phone before the sync settles.
      await put([9]);
      sync.gate!.complete();
      await settle(tester);

      expect(moment(), findsNothing);
      expect(service.memory.repairOffered, isEmpty);
      expect(service.state.value.current, 6);
    });

    testWidgets('first run on a journal with history shows nothing', (
      tester,
    ) async {
      await put([for (var d = 1; d <= 9; d++) d]);
      await journalBox.put(
        'feb28',
        JournalModel(
          id: '${DateTime(2027, 2, 28, 9).microsecondsSinceEpoch}',
          timestamp: DateTime(2027, 2, 28, 9),
          json: _text,
        ),
      );
      await tester.pumpWidget(app());

      unawaited(service.checkOnOpen());
      await settle(tester);

      expect(moment(), findsNothing);
      expect(service.earned.keys, containsAll(['entries-1', 'streak-1']));
      expect(service.memory.baselined, isTrue);
    });
  });

  group('after sync', () {
    late FakeBackend backend;
    late _RunSync run;

    setUp(() async {
      backend = FakeBackend();
      // * In memory, like the other boxes; the run finds it open.
      await Hive.openBox<dynamic>('sync_state_user1', bytes: Uint8List(0));
      Get.delete<SyncService>(force: true);
      run = Get.put<SyncService>(_RunSync(backend)) as _RunSync;
      userData.value = UserModel(id: 'user1');
    });

    tearDown(() => userData.value = UserModel());

    /// Phone A's entry on [day] at 8:00, waiting on the backend.
    void fromPhoneA(DateTime day) {
      final at = DateTime(day.year, day.month, day.day, 8);
      backend.putRecord(
        SyncRecord(
          JournalModel(
            id: '${at.microsecondsSinceEpoch}',
            timestamp: at,
            json: _text,
          ),
        ),
      );
    }

    /// Writing on this phone: an editor opens, an entry made now is kept
    /// (unless [makeEntry] is false: an old entry is only read or tidied)
    /// and the editor closes.
    Future<void> write(
      WidgetTester tester, {
      bool makeEntry = true,
      Future<void> Function()? meanwhile,
    }) async {
      service.editorOpened();
      if (makeEntry) {
        final made = JournalModel(
          id: '${now.microsecondsSinceEpoch}',
          timestamp: now,
          json: _text,
        );
        NewEntries.mark(made.id!);
        await journalBox.put(made.id!, made);
      }
      await meanwhile?.call();
      service.editorClosed();
      await settle(tester);
      // * The search index rebuild after the sync's refresh.
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('history that lands after the open check timed out is not '
        'celebrated', (tester) async {
      await tester.pumpWidget(app());
      // * A new phone: the first sync takes longer than the open check
      // * waits, so the first run marks an empty journal.
      unawaited(service.checkOnOpen());
      await tester.pump(const Duration(seconds: 16));
      expect(service.memory.baselined, isTrue);
      expect(service.earned, isEmpty);

      // * 30 days in a row, up to this morning.
      for (var d = 0; d < 30; d++) {
        fromPhoneA(DateTime(2027, 3, 10 - d));
      }
      await run.syncNow();
      await settle(tester);
      expect(moment(), findsNothing);
      expect(service.state.value.current, 30);
      expect(service.earned.keys, containsAll(['streak-2', 'entries-1']));

      await write(tester);
      expect(find.text('30 days in a row'), findsNothing);
      expect(moment(), findsNothing);
    });

    testWidgets("a milestone phone A's writing reached shows nothing here, "
        'even with an editor open', (tester) async {
      await put([4, 5, 6, 7, 8, 9]);
      await baselined();
      await tester.pumpWidget(app());
      unawaited(service.checkOnOpen());
      await run.syncNow();
      await settle(tester);
      expect(moment(), findsNothing);
      expect(service.state.value.current, 6);

      // * Phone A wrote this morning: 7 days. It arrives while an old
      // * entry is open here.
      fromPhoneA(DateTime(2027, 3, 10));
      await write(
        tester,
        makeEntry: false,
        meanwhile: () async {
          await run.syncNow();
          await settle(tester);
        },
      );

      expect(service.state.value.current, 7);
      expect(find.text('7 days in a row'), findsNothing);
      expect(moment(), findsNothing);
      expect(service.earned.keys, contains('streak-1'));
    });

    testWidgets('writing here still celebrates when a sync lands meanwhile', (
      tester,
    ) async {
      await put([4, 5, 6, 7, 8, 9]);
      await baselined();
      await tester.pumpWidget(app());
      unawaited(service.checkOnOpen());
      await run.syncNow();
      await settle(tester);
      expect(moment(), findsNothing);

      // * Something old from phone A, while this phone writes today.
      fromPhoneA(DateTime(2027, 2, 1));
      await write(
        tester,
        meanwhile: () async {
          await run.syncNow();
          await settle(tester);
        },
      );

      expect(find.text('7 days in a row'), findsOneWidget);
      await press(tester, 'Keep going');
      expect(find.text('Nib found something shiny'), findsOneWidget);
      await press(tester, 'Close');
      expect(moment(), findsNothing);
    });
  });

  testWidgets('signing out while the open check waits shows nothing', (
    tester,
  ) async {
    final accounts = Get.put<AccountService>(_Accounts('user1'));
    await put([7, 8, 9]);
    await baselined();
    now = _day(10, 17, 30);
    sync.gate = Completer<void>();
    await tester.pumpWidget(app());
    unawaited(service.checkOnOpen());
    await settle(tester);

    // * As UserController.clear does in the worst order: the account is
    // * gone and sync lets go of its waiters before the streak box closes.
    accounts.account.value = null;
    sync.gate!.complete();
    await settle(tester);

    expect(moment(), findsNothing);
    expect(service.memory.lastRiskDay, isNull);
  });

  testWidgets('after writing, the milestone then the badges show, once', (
    tester,
  ) async {
    await put([4, 5, 6, 7, 8, 9]);
    await tester.pumpWidget(app());
    unawaited(service.checkOnOpen());
    await settle(tester);
    expect(moment(), findsNothing);

    service.editorOpened();
    await journalBox.put(
      'today',
      JournalModel(id: '${now.microsecondsSinceEpoch}', timestamp: now),
    );
    service.editorClosed();
    await tester.pump(const Duration(milliseconds: 300));
    expect(moment(), findsNothing, reason: 'waits 500 ms');
    await settle(tester);

    expect(find.text('7 days in a row'), findsOneWidget);
    await press(tester, 'Keep going');

    expect(find.text('Nib found something shiny'), findsOneWidget);
    expect(tester.widget<BadgeArt>(find.byType(BadgeArt)).size, 160);
    await press(tester, 'Close');
    expect(moment(), findsNothing);
    expect(service.earned.keys, contains('streak-1'));

    service.editorOpened();
    service.editorClosed();
    await settle(tester);
    expect(moment(), findsNothing);
  });

  testWidgets('with an editor open, a due check waits until it closes', (
    tester,
  ) async {
    await put([7, 8, 9]);
    now = _day(10, 12);
    await tester.pumpWidget(app());
    unawaited(service.checkOnOpen());
    await settle(tester);
    expect(moment(), findsNothing);

    selectedEntryId.value = _entry(9).id!;
    await settle(tester);
    expect(find.byType(Journal), findsOneWidget);

    now = _day(10, 17, 30);
    await resume(tester);
    expect(moment(), findsNothing);

    selectedEntryId.value = '';
    await settle(tester);
    expect(find.text('Nib saved you a seat'), findsOneWidget);
  });

  testWidgets('"about to end" shows once a day, not on a second resume', (
    tester,
  ) async {
    await put([7, 8, 9]);
    now = _day(10, 12);
    await tester.pumpWidget(app());
    unawaited(service.checkOnOpen());
    await settle(tester);
    expect(moment(), findsNothing);

    now = _day(10, 17, 30);
    await resume(tester);
    expect(find.text('Nib saved you a seat'), findsOneWidget);
    expect(find.text('Write today to keep your 3-day streak.'), findsOneWidget);
    await press(tester, 'Later');
    expect(moment(), findsNothing);

    now = _day(10, 17, 45);
    await resume(tester);
    expect(moment(), findsNothing);
  });

  testWidgets('repair offer writes about the missed day, then "restored"', (
    tester,
  ) async {
    await put([4, 5, 6, 7, 8]);
    await baselined();
    await tester.pumpWidget(app());
    unawaited(service.checkOnOpen());
    await settle(tester);

    expect(
      find.text(
        'Your 5-day streak paused on Tuesday. '
        'Write about Tuesday to pick it back up.',
      ),
      findsOneWidget,
    );
    await press(tester, 'Write about Tuesday');

    expect(moment(), findsNothing);
    expect(find.byType(JournalPage), findsOneWidget);
    final made = journalBox.get('${now.microsecondsSinceEpoch}')!;
    expect(made.timestamp, _day(9, 10));

    tester
        .widget<QuillEditor>(find.byType(QuillEditor))
        .controller
        .replaceText(0, 0, 'About Tuesday', null);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await settle(tester);

    expect(find.byType(JournalPage), findsNothing);
    // * The check runs 500 ms after the editor has gone.
    await settle(tester);
    expect(find.text('Your streak is back: 6 days.'), findsOneWidget);
  });

  testWidgets('a two-day offer asks for both days, starting with the first', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: StreakMomentScreen(
          moment: StreakMoment(
            kind: MomentKind.repairOffer,
            count: 6,
            day: _day(8),
            days: [_day(8), _day(9)],
          ),
        ),
      ),
    );
    expect(
      find.text(
        'Your 6-day streak paused on Monday. '
        'Write about Monday and Tuesday to pick it back up.',
      ),
      findsOneWidget,
    );
    expect(find.text('Write about Monday'), findsOneWidget);
  });

  testWidgets('two frozen days show one screen', (tester) async {
    // * 16 days in a row to Sunday 7 March earn 2 freezes; Monday and
    // * Tuesday spend them.
    await journalBox.putAll({
      for (var d = 0; d < 16; d++)
        for (final e in [
          JournalModel(
            id: '${DateTime(2027, 2, 20 + d, 9).microsecondsSinceEpoch}',
            timestamp: DateTime(2027, 2, 20 + d, 9),
            json: _text,
          ),
        ])
          e.id!: e,
    });
    await baselined();
    await tester.pumpWidget(app());
    unawaited(service.checkOnOpen());
    await settle(tester);

    expect(service.state.value.current, 16);
    expect(find.text('Your streak is safe'), findsOneWidget);
    expect(
      find.text('2 freezes kept your 16-day streak safe.'),
      findsOneWidget,
    );
    await press(tester, 'Nice');
    expect(moment(), findsNothing);
  });

  testWidgets('checkAfterImport stores new badges without a screen', (
    tester,
  ) async {
    await baselined();
    await tester.pumpWidget(app());
    await put([for (var d = 1; d <= 10; d++) d]);

    await service.checkAfterImport();
    await settle(tester);

    expect(sync.settledCalls, 0);
    expect(moment(), findsNothing);
    expect(service.earned.keys, containsAll(['entries-1', 'streak-1']));
  });

  testWidgets('"about to end" says a held freeze covers today', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: StreakMomentScreen(
          moment: StreakMoment(
            kind: MomentKind.aboutToEnd,
            count: 12,
            freezes: 1,
          ),
        ),
      ),
    );
    expect(
      find.text(
        'Write today to keep your 12-day streak. '
        "A freeze will cover today if you don't.",
      ),
      findsOneWidget,
    );
  });

  group('SyncService.settled', () {
    test('completes at once when sync is off', () async {
      final off = _RealSync(on: false);
      await off.settled().timeout(const Duration(milliseconds: 100));
    });

    test('waits for a Chirp account\'s Drive setting to load', () async {
      Get.put<AccountService>(_Accounts('user1'));
      userData.value = UserModel();
      final live = Get.put<_LiveSync>(_LiveSync(), tag: 'live');
      addTearDown(() {
        live.on = false;
        userData.value = UserModel();
      });

      final watch = Stopwatch()..start();
      await live.settled(timeout: const Duration(milliseconds: 50));
      expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(40));

      var done = false;
      unawaited(live.settled().then((_) => done = true));
      await Future<void>.delayed(Duration.zero);
      expect(done, isFalse);

      // * The user doc arrives with Drive backup off.
      userData.value = UserModel(id: 'user1');
      await Future<void>.delayed(Duration.zero);
      expect(done, isTrue);
    });

    test('switching sync off mid-wait lets go', () async {
      userData.value = UserModel(id: 'user1');
      final live = Get.put<_LiveSync>(_LiveSync()..on = true, tag: 'live');
      addTearDown(() {
        live.on = false;
        userData.value = UserModel();
      });

      var done = false;
      unawaited(live.settled().then((_) => done = true));
      await Future<void>.delayed(Duration.zero);
      expect(done, isFalse);

      live.on = false;
      userData.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(done, isTrue);
    });

    test('waits for the first run, or the timeout', () async {
      final real = _RealSync(on: true);
      final watch = Stopwatch()..start();
      await real.settled(timeout: const Duration(milliseconds: 50));
      expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(40));

      var done = false;
      unawaited(real.settled().then((_) => done = true));
      await Future<void>.delayed(Duration.zero);
      expect(done, isFalse);

      userData.value = UserModel(id: 'user1');
      await real.syncNow();
      await Future<void>.delayed(Duration.zero);
      expect(done, isTrue);
      await real.settled().timeout(const Duration(milliseconds: 100));
      userData.value = UserModel();
    });
  });
}
