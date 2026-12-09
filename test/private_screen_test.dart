import 'dart:async';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/journal/journal.dart';
import 'package:chirp_journal/screens/other/entry_list.dart';
import 'package:chirp_journal/screens/private/private_screen.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/services/home_rows.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/private_auth.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:local_auth/error_codes.dart' as auth_error;
import 'package:local_auth/local_auth.dart';

/// Records saves and splits the lists like the real controller does,
/// without opening Hive.
class _FakeEntries extends JournalEntriesController {
  final savedEntries = <JournalModel>[];

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}

  @override
  Future<void> saveEntriesToLocalStorage(dynamic entries) async {
    savedEntries.add(entries as JournalModel);
    journalEntriesList.value = [
      for (final e in allJournalEntries)
        if (!e.isPrivate) e,
    ];
    privateEntriesList.value = [
      for (final e in allJournalEntries)
        if (e.isPrivate) e,
    ];
  }
}

class _FakeAuth extends Fake implements LocalAuthentication {
  _FakeAuth({this.supported = true, this.result = true, this.error});

  final bool supported;
  final bool result;
  final PlatformException? error;
  AuthenticationOptions? options;
  String? reason;

  @override
  Future<bool> isDeviceSupported() async => supported;

  // authenticate takes a type local_auth does not export, so it is
  // answered here instead of overridden.
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != #authenticate) {
      return super.noSuchMethod(invocation);
    }
    reason = invocation.namedArguments[#localizedReason] as String;
    options = invocation.namedArguments[#options] as AuthenticationOptions;
    if (error != null) return Future<bool>.error(error!);
    return Future<bool>.value(result);
  }
}

JournalModel _entry(String id, String text, DateTime at, {int privacy = 0}) =>
    JournalModel(
      id: id,
      json: '[{"insert":"$text\\n"}]',
      timestamp: at,
      privacyLevel: privacy,
    );

void main() {
  late _FakeEntries entries;

  setUp(() {
    KeyboardVisibilityTesting.setVisibilityForTesting(false);
    entries =
        Get.put<JournalEntriesController>(_FakeEntries(), permanent: true)
            as _FakeEntries;
    allJournalEntries.assignAll([
      _entry('a', 'Open one', DateTime(2026, 12, 7, 9)),
      _entry('p1', 'Older secret', DateTime(2026, 12, 6, 9), privacy: 1),
      _entry('p2', 'Newer secret', DateTime(2026, 12, 8, 9), privacy: 1),
    ]);
    journalEntriesList.value = [allJournalEntries[0]];
    privateEntriesList.value = [allJournalEntries[2], allJournalEntries[1]];
    selectedEntryId.value = '';
    appData.value = AppData();
  });

  tearDown(() {
    Get.reset();
    NewEntries.clearAll();
    journalEntriesList.clear();
    allJournalEntries.clear();
    privateEntriesList.clear();
    selectedEntryId.value = '';
  });

  group('authenticatePrivate', () {
    test('is noDeviceLock when the device has no screen lock', () async {
      final auth = _FakeAuth(supported: false);
      expect(
        await authenticatePrivate(auth: auth),
        PrivateAuthResult.noDeviceLock,
      );
      expect(auth.reason, isNull);
    });

    test('asks for biometrics or the device PIN', () async {
      final auth = _FakeAuth();
      expect(await authenticatePrivate(auth: auth), PrivateAuthResult.ok);
      expect(auth.reason, 'Unlock your private entries');
      expect(auth.options!.biometricOnly, isFalse);
    });

    test('is cancelled when the user does not unlock', () async {
      expect(
        await authenticatePrivate(auth: _FakeAuth(result: false)),
        PrivateAuthResult.cancelled,
      );
    });

    test('is cancelled, not a crash, when the platform throws', () async {
      final auth = _FakeAuth(
        error: PlatformException(code: 'auth_in_progress'),
      );
      expect(
        await authenticatePrivate(auth: auth),
        PrivateAuthResult.cancelled,
      );
    });

    test('is noDeviceLock when no lock is set up', () async {
      for (final code in [
        auth_error.passcodeNotSet,
        auth_error.notEnrolled,
        auth_error.notAvailable,
      ]) {
        final auth = _FakeAuth(error: PlatformException(code: code));
        expect(
          await authenticatePrivate(auth: auth),
          PrivateAuthResult.noDeviceLock,
          reason: code,
        );
      }
    });
  });

  group('PrivateScreen', () {
    /// Opens the screen from a button so popping can be seen.
    Future<void> show(
      WidgetTester tester,
      Future<PrivateAuthResult> Function() authenticate, {
      Duration lockGrace = const Duration(minutes: 3),
    }) async {
      // * The 60 px date column overflows with the test font; see
      // * home_rows_test.dart.
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('RenderFlex overflowed')) {
          return;
        }
        original?.call(details);
      };
      addTearDown(() => FlutterError.onError = original);
      await tester.pumpWidget(
        GetMaterialApp(
          getPages: [
            GetPage(name: RouteClass.journal, page: () => const SizedBox()),
          ],
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PrivateScreen(
                        authenticate: authenticate,
                        lockGrace: lockGrace,
                      ),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    testWidgets('lists private entries newest first after unlocking', (
      tester,
    ) async {
      await show(tester, () async => PrivateAuthResult.ok);
      final rows = tester
          .widgetList<EntryListWidget>(find.byType(EntryListWidget))
          .map((w) => w.entry.id)
          .toList();
      expect(rows, ['p2', 'p1']);
      expect(find.textContaining('Google Drive'), findsOneWidget);
      expect(find.textContaining('hidden, not encrypted'), findsOneWidget);
    });

    testWidgets('shows nothing private until unlocked', (tester) async {
      final unlock = Completer<PrivateAuthResult>();
      await show(tester, () => unlock.future);
      expect(find.byType(EntryListWidget), findsNothing);
      unlock.complete(PrivateAuthResult.ok);
      await tester.pump();
      expect(find.byType(EntryListWidget), findsNWidgets(2));
    });

    testWidgets('pops when the unlock is cancelled', (tester) async {
      await show(tester, () async => PrivateAuthResult.cancelled);
      expect(find.byType(PrivateScreen), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });

    testWidgets('explains when the device has no screen lock', (tester) async {
      await show(tester, () async => PrivateAuthResult.noDeviceLock);
      expect(
        find.text(
          'Set up a screen lock on this device to use private entries.',
        ),
        findsOneWidget,
      );
      expect(find.byType(EntryListWidget), findsNothing);
    });

    testWidgets('locks again when the app is paused', (tester) async {
      await show(tester, () async => PrivateAuthResult.ok);
      expect(find.byType(PrivateScreen), findsOneWidget);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      // Frames stop while paused; resume so the pop can draw.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(PrivateScreen), findsNothing);
    });

    testWidgets('locks an entry opened from it when the app is paused', (
      tester,
    ) async {
      await show(tester, () async => PrivateAuthResult.ok);
      await tester.tap(find.byType(EntryListWidget).first);
      await tester.pump(const Duration(milliseconds: 500));
      expect(Get.currentRoute, RouteClass.journal);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(PrivateScreen), findsNothing);
      expect(find.text('open'), findsOneWidget);
    });

    /// Opens an entry from the list, then starts an external activity
    /// (the camera) from it, which pauses the app until [done] completes.
    Future<({Future<void> camera})> openCamera(
      WidgetTester tester,
      Completer<void> done,
    ) async {
      await tester.tap(find.byType(EntryListWidget).first);
      await tester.pump(const Duration(milliseconds: 500));
      expect(Get.currentRoute, RouteClass.journal);
      final camera = ExternalActivity.run(() => done.future);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      return (camera: camera);
    }

    testWidgets('stays unlocked while the camera an entry opened is up', (
      tester,
    ) async {
      addTearDown(ExternalActivity.reset);
      await show(tester, () async => PrivateAuthResult.ok);
      final done = Completer<void>();
      final (:camera) = await openCamera(tester, done);
      expect(Get.currentRoute, RouteClass.journal);
      expect(find.byType(PrivateScreen, skipOffstage: false), findsOneWidget);
      done.complete();
      await camera;
      expect(ExternalActivity.active, isFalse);

      // * Leaving the app afterwards still locks.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(PrivateScreen, skipOffstage: false), findsNothing);
    });

    testWidgets('locks if the app stays away past the grace period', (
      tester,
    ) async {
      addTearDown(ExternalActivity.reset);
      await show(
        tester,
        () async => PrivateAuthResult.ok,
        lockGrace: Duration.zero,
      );
      final done = Completer<void>();
      final (:camera) = await openCamera(tester, done);
      expect(find.byType(PrivateScreen, skipOffstage: false), findsNothing);
      expect(find.text('open'), findsOneWidget);
      done.complete();
      await camera;
    });

    testWidgets('does not lock because the unlock prompt paused the app', (
      tester,
    ) async {
      final unlock = Completer<PrivateAuthResult>();
      await show(tester, () => unlock.future);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      unlock.complete(PrivateAuthResult.ok);
      await tester.pump();
      expect(find.byType(PrivateScreen), findsOneWidget);
      expect(find.byType(EntryListWidget), findsNWidgets(2));
    });

    testWidgets('shows an empty note when nothing is private', (tester) async {
      privateEntriesList.clear();
      await show(tester, () async => PrivateAuthResult.ok);
      expect(find.text('No private entries yet.'), findsOneWidget);
    });
  });

  group('Make private menu item', () {
    Finder menu() => find.byWidgetPredicate((w) => w is PopupMenuButton);

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    Future<void> open(
      WidgetTester tester,
      String id, {
      bool twoPane = false,
    }) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: Journal(entryId: id, isTwoPane: twoPane),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }

    Future<void> choose(WidgetTester tester, String label) async {
      await tester.tap(menu());
      await settle(tester);
      await tester.tap(find.text(label));
      await settle(tester);
      // Lets the confirmation snackbar finish and go.
      await tester.pump(const Duration(seconds: 5));
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('makes an entry private and moves it between lists', (
      tester,
    ) async {
      await open(tester, 'a');
      await choose(tester, 'Make private');
      expect(entries.savedEntries.last.id, 'a');
      expect(entries.savedEntries.last.privacyLevel, 1);
      expect(journalEntriesList, isEmpty);
      expect(privateEntriesList.map((e) => e.id), contains('a'));
    });

    testWidgets('makes a private entry not private again', (tester) async {
      await open(tester, 'p1');
      await choose(tester, 'Make not private');
      expect(entries.savedEntries.last.privacyLevel, 0);
      expect(journalEntriesList.map((e) => e.id), contains('p1'));
      expect(privateEntriesList.map((e) => e.id), isNot(contains('p1')));
    });

    testWidgets('private pinned entries count toward the pin limit', (
      tester,
    ) async {
      allJournalEntries.addAll([
        for (var i = 0; i < maxPinned; i++)
          _entry('pp$i', 'Pinned secret', DateTime(2026, 12, 1, i), privacy: 1)
            ..pinned = true,
      ]);
      await open(tester, 'a');
      await choose(tester, 'Pin to top');
      expect(entries.savedEntries, isEmpty);
      expect(allJournalEntries.first.pinned, isFalse);
    });

    testWidgets('closes the two-pane editor when making private', (
      tester,
    ) async {
      selectedEntryId.value = 'a';
      await open(tester, 'a', twoPane: true);
      await choose(tester, 'Make private');
      expect(selectedEntryId.value, '');
    });
  });
}
