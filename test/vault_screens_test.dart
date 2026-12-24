import 'dart:async';
import 'dart:convert';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/journal/journal.dart';
import 'package:chirp_journal/screens/journal/journal_media_carousel.dart';
import 'package:chirp_journal/screens/settings/appearance.dart';
import 'package:chirp_journal/screens/settings/import_export.dart';
import 'package:chirp_journal/screens/settings/vault_settings.dart';
import 'package:chirp_journal/screens/vault/vault_flows.dart';
import 'package:chirp_journal/screens/vault/vault_setup_screen.dart';
import 'package:chirp_journal/screens/vault/vault_unlock_screen.dart';
import 'package:chirp_journal/services/vault/vault_biometric.dart';
import 'package:chirp_journal/services/vault/vault_crypto.dart' as vc;
import 'package:chirp_journal/services/vault/vault_entries.dart';
import 'package:chirp_journal/services/vault/vault_key_record.dart';
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/drawers_widget.dart';
import 'package:chirp_journal/widgets/vault/vault_button.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';

import 'support/journal_harness.dart';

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

const _pin = '482913';

/// A 1x1 transparent PNG.
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// A widget test that lets the timers the app starts on unlock (the
  /// notification reschedule's 2 s debounce) run out before it ends.
  void screenTest(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        await body(tester);
        await tester.pump(const Duration(seconds: 3));
      });

  final h = JournalHarness();
  late VaultService vault;
  late DateTime now;
  const channel = MethodChannel('chirp/vault');

  setUp(() async {
    await h.setUp();
    FlutterSecureStorage.setMockInitialValues({});
    DecryptedMedia.resetChain();
    now = DateTime(2026, 12, 13, 12);
    // * In memory: open the vault box before the service does.
    await Hive.openBox<dynamic>(
      VaultService.boxName('uid-1'),
      bytes: Uint8List(0),
    );
    vault = VaultService()
      ..clock = (() => now)
      ..pinIterations = 1000
      ..startTimer = ((_, _) => _IdleTimer());
    VaultService.instance = vault;
    await vault.open('uid-1');
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    await vault.close();
    VaultEntries.close();
    VaultMediaQueue.cancel();
    await h.tearDown();
  });

  /// Lets real async work (key wrapping, storage) finish between frames.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
  }

  Future<void> typePin(WidgetTester tester, String digits) async {
    for (final d in digits.split('')) {
      await tester.tap(find.byKey(ValueKey('pin-$d')));
      await tester.pump();
    }
  }

  Future<void> enterPin(WidgetTester tester, String digits) async {
    await typePin(tester, digits);
    await tester.tap(find.byKey(const ValueKey('pin-ok')));
    await settle(tester);
  }

  Future<void> host(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(GetMaterialApp(home: child));
    await tester.pump();
  }

  /// Opens [screen] on top of a home page and gives back what it pops.
  Future<Future<bool?>> push(WidgetTester tester, Widget screen) async {
    await host(tester, const Scaffold(body: Text('home')));
    final result = Get.to<bool>(() => screen);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return result!;
  }

  Future<String> setUpVault(WidgetTester tester) async =>
      (await tester.runAsync(() => vault.setUp(_pin)))!;

  /// Walks setup to the recovery code; returns the code shown.
  Future<String> setupToCode(WidgetTester tester) async {
    await tester.tap(find.text('Choose a PIN'));
    await tester.pump();
    await enterPin(tester, _pin);
    await enterPin(tester, _pin);
    final shown = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data ?? '')
        .firstWhere(
          (s) => RegExp(r'^([0-9A-Z]{4}-){5}[0-9A-Z]{4}$').hasMatch(s),
        );
    return shown;
  }

  screenTest(
    'the vault button shows the same closed lock with no vault and with a '
    'locked vault',
    (tester) async {
      await host(tester, const Scaffold(body: VaultButton()));
      Icon icon() => tester.widget<Icon>(find.byType(Icon));
      final none = icon().icon;
      expect(none, Icons.lock_outline);
      expect(find.byTooltip('Vault'), findsOneWidget);

      await setUpVault(tester);
      await tester.runAsync(vault.lock);
      await tester.pump();
      expect(vault.state.value, VaultState.locked);
      expect(icon().icon, none);

      await tester.runAsync(() => vault.unlockWithPin(_pin));
      await tester.pump();
      expect(icon().icon, Icons.lock_open);
    },
  );

  screenTest('setup refuses 5 digits and a mismatched repeat', (tester) async {
    await push(tester, VaultSetupScreen(syncFirst: () async {}));
    await tester.tap(find.text('Choose a PIN'));
    await tester.pump();

    await enterPin(tester, '48291');
    expect(find.text('Choose a vault PIN'), findsOneWidget);

    await enterPin(tester, '3'); // * Now 6 digits.
    expect(find.text('Type your PIN again'), findsOneWidget);
    await enterPin(tester, '111111');
    expect(find.text('Choose a vault PIN'), findsOneWidget);
    expect(find.textContaining("didn't match"), findsOneWidget);
    expect(vault.state.value, VaultState.none);
  });

  screenTest('setup shows the warning before anything else', (tester) async {
    await push(tester, VaultSetupScreen(syncFirst: () async {}));
    expect(
      find.text(
        'If you forget your vault PIN and lose your recovery code, the '
        'entries in your vault are gone for good. Nobody, not even us, can '
        'get them back.',
      ),
      findsOneWidget,
    );
  });

  screenTest(
    'setup shows the recovery code without a copy button and needs the last '
    'group typed back',
    (tester) async {
      await push(tester, VaultSetupScreen(syncFirst: () async {}));
      final code = await setupToCode(tester);
      expect(
        find.text('Write this down somewhere only you can find.'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.copy), findsNothing);
      expect(find.byIcon(Icons.content_copy), findsNothing);
      expect(find.textContaining('Copy'), findsNothing);
      expect(find.byType(SelectableText), findsNothing);

      await tester.tap(find.text("I've written it down"));
      await tester.pump();
      FilledButton next() => tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Continue'),
      );
      await tester.enterText(find.byType(TextField), 'ZZZZ');
      await tester.pump();
      expect(next().onPressed, isNull);
      await tester.enterText(
        find.byType(TextField),
        code.split('-').last.toLowerCase(),
      );
      await tester.pump();
      expect(next().onPressed, isNotNull);
    },
  );

  screenTest(
    'setup done says "Entries you made private are now in the vault" even '
    'with none',
    (tester) async {
      final result = await push(
        tester,
        VaultSetupScreen(syncFirst: () async {}),
      );
      final code = await setupToCode(tester);
      await tester.tap(find.text("I've written it down"));
      await tester.pump();
      await tester.enterText(find.byType(TextField), code.split('-').last);
      await tester.pump();
      await tester.tap(find.text('Continue'));
      await tester.pump();
      expect(
        find.text('Entries you made private are now in the vault'),
        findsOneWidget,
      );
      await tester.tap(find.text('Done'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(await result, isTrue);
      expect(vault.state.value, VaultState.unlocked);
    },
  );

  screenTest(
    'setup switches to unlock when a vault arrives from another phone',
    (tester) async {
      final key = vc.newVaultKey();
      final wrapped = (await tester.runAsync(
        () => vc.wrapWithPin(key, '555777', iterations: 1000),
      ))!;
      final code = vc.parseRecoveryCode(vc.newRecoveryCode())!;
      final record = VaultKeyRecord(
        vaultId: 'other',
        createdAt: now.toUtc(),
        updatedAt: now.toUtc(),
        pinSalt: wrapped.salt,
        pinIterations: wrapped.iterations,
        pinWrapped: wrapped.wrapped,
        recoveryWrapped: (await tester.runAsync(
          () => vc.wrapWithRecovery(key, code),
        ))!,
      );
      final result = await push(
        tester,
        VaultSetupScreen(syncFirst: () => vault.adoptRecord(record)),
      );
      await settle(tester);
      expect(
        find.text('Your vault is already set up on another phone'),
        findsOneWidget,
      );
      expect(find.text('Choose a PIN'), findsNothing);
      await enterPin(tester, '555777');
      await tester.pump(const Duration(milliseconds: 400));
      expect(await result, isTrue);
      expect(vault.state.value, VaultState.unlocked);
    },
  );

  screenTest('unlock shows the wait after 5 wrong PINs', (tester) async {
    await setUpVault(tester);
    await tester.runAsync(vault.lock);
    await push(tester, const VaultUnlockScreen());
    for (var i = 0; i < 4; i++) {
      await enterPin(tester, '000000');
      expect(find.text('Wrong PIN'), findsOneWidget);
    }
    await enterPin(tester, '000000');
    expect(find.text('Try again in 0:30'), findsOneWidget);

    // * The right PIN is refused during the wait.
    await enterPin(tester, _pin);
    expect(vault.state.value, VaultState.locked);

    now = now.add(const Duration(seconds: 31));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('Try again in'), findsNothing);
  });

  screenTest('unlock with the right PIN pops true', (tester) async {
    await setUpVault(tester);
    await tester.runAsync(vault.lock);
    final result = await push(tester, const VaultUnlockScreen());
    await enterPin(tester, _pin);
    await tester.pump(const Duration(milliseconds: 400));
    expect(await result, isTrue);
    expect(vault.state.value, VaultState.unlocked);
  });

  screenTest('Forgot PIN sets a new PIN from the recovery code', (
    tester,
  ) async {
    final code = await setUpVault(tester);
    await tester.runAsync(vault.lock);
    final result = await push(tester, const VaultUnlockScreen());
    await tester.tap(find.text('Forgot PIN?'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), code);
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pump();
    await enterPin(tester, '246810');
    await enterPin(tester, '246810');
    await tester.pump(const Duration(milliseconds: 400));
    expect(await result, isTrue);
    expect(vault.state.value, VaultState.unlocked);

    await tester.runAsync(vault.lock);
    expect(
      await tester.runAsync(() => vault.unlockWithPin('246810')),
      UnlockResult.ok,
    );
  });

  screenTest(
    "unlock offers to move another vault's entries in, with that vault's PIN",
    (tester) async {
      // * This phone made vault A and sealed an entry in it.
      await journalBox.put(
        'a',
        JournalModel(
          id: 'a',
          json: '[{"insert":"in a\\n"}]',
          timestamp: now,
          privacyLevel: 1,
        ),
      );
      await setUpVault(tester);
      expect(journalBox.get('a')!.isVaultStub, isTrue);

      // * An earlier vault B, made on another phone, wins.
      final key = vc.newVaultKey();
      final wrapped = (await tester.runAsync(
        () => vc.wrapWithPin(key, '555777', iterations: 1000),
      ))!;
      final record = VaultKeyRecord(
        vaultId: 'b',
        createdAt: now.subtract(const Duration(days: 1)).toUtc(),
        updatedAt: now.toUtc(),
        pinSalt: wrapped.salt,
        pinIterations: wrapped.iterations,
        pinWrapped: wrapped.wrapped,
        recoveryWrapped: (await tester.runAsync(
          () => vc.wrapWithRecovery(
            key,
            vc.parseRecoveryCode(vc.newRecoveryCode())!,
          ),
        ))!,
      );
      await tester.runAsync(() => vault.adoptRecord(record));
      expect(vault.hasRetired, isTrue);

      final result = await push(tester, const VaultUnlockScreen());
      await enterPin(tester, '555777');
      expect(
        find.text(
          'Some entries on this phone are from another vault. Enter that '
          "vault's PIN to move them in.",
        ),
        findsOneWidget,
      );
      await enterPin(tester, _pin);
      await tester.pump(const Duration(milliseconds: 400));
      expect(await result, isTrue);
      expect(vault.hasRetired, isFalse);
      expect(journalEntriesList.map((e) => e.id), contains('a'));
    },
  );

  screenTest('the fingerprint switch shows the fixed warning before turning '
      'on', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'available':
            case 'enable':
              return true;
          }
          return null;
        });
    await setUpVault(tester);
    await host(tester, const VaultSettingsScreen());
    await settle(tester);
    const warning =
        'Anyone whose fingerprint or face is set up on this phone will be '
        'able to open your vault';

    await tester.tap(find.text('Use fingerprint'));
    await tester.pump();
    expect(find.textContaining(warning), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(vault.fingerprintOn.value, isFalse);

    await tester.tap(find.text('Use fingerprint'));
    await tester.pump();
    await tester.tap(find.text('Turn on'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await enterPin(tester, _pin);
    await tester.pump(const Duration(milliseconds: 400));
    expect(vault.fingerprintOn.value, isTrue);
  });

  screenTest('an iPhone with Face ID never says fingerprint', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            channel,
            (call) async => switch (call.method) {
              'kind' => 'face',
              'available' || 'enable' => true,
              _ => null,
            },
          );
      await setUpVault(tester);
      await host(tester, const VaultSettingsScreen());
      await settle(tester);
      expect(find.text('Use Face ID'), findsOneWidget);
      expect(
        find.textContaining(RegExp('fingerprint', caseSensitive: false)),
        findsNothing,
      );

      await tester.tap(find.text('Use Face ID'));
      await tester.pump();
      expect(find.text('Use Face ID?'), findsOneWidget);
      expect(
        find.textContaining('Anyone whose face is set up'),
        findsOneWidget,
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
      VaultBiometric.kind = BiometricKind.fingerprint;
    }
  });

  screenTest('the fingerprint switch is hidden when the phone has none', (
    tester,
  ) async {
    await setUpVault(tester);
    await host(tester, const VaultSettingsScreen());
    await settle(tester);
    expect(find.text('Change PIN'), findsOneWidget);
    expect(find.text('Use fingerprint'), findsNothing);
  });

  screenTest('Settings › Vault with no vault offers to set one up', (
    tester,
  ) async {
    await host(tester, const VaultSettingsScreen());
    await settle(tester);
    expect(find.text('Set up your vault'), findsOneWidget);
    expect(find.text('Change PIN'), findsNothing);
  });

  screenTest('Lock after saves the minutes', (tester) async {
    await setUpVault(tester);
    await host(tester, const VaultSettingsScreen());
    await settle(tester);
    await tester.tap(find.text('1 min'));
    await settle(tester);
    expect(appData.value.vaultLockMinutes, 1);
    expect(appDataBox.get('user_data')?.vaultLockMinutes, 1);
  });

  screenTest('askIncludeVault: cancel is null, Export gives the tick', (
    tester,
  ) async {
    await host(tester, const Scaffold(body: Text('home')));
    final context = tester.element(find.text('home'));

    var answer = askIncludeVault(context);
    await tester.pump();
    expect(
      find.text('Anyone who opens this file can read these entries.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(await answer, isNull);

    answer = askIncludeVault(context);
    await tester.pump();
    await tester.tap(find.text('Export'));
    await tester.pump();
    expect(await answer, isFalse);

    answer = askIncludeVault(context);
    await tester.pump();
    await tester.tap(find.text('Include vault entries'));
    await tester.pump();
    await tester.tap(find.text('Export'));
    await tester.pump();
    expect(await answer, isTrue);
  });

  /// A vault entry 'v1' with a photo, sealed and open in memory.
  Future<void> vaultEntry(WidgetTester tester, {bool photo = false}) async {
    await setUpVault(tester);
    if (photo) h.photo('p.jpg', _png);
    await tester.runAsync(() async {
      await h.save(
        JournalModel(
          id: 'v1',
          timestamp: DateTime(2026, 12, 13, 9),
          json: '[{"insert":"secret\\n"}]',
          images: [if (photo) 'p.jpg'],
          privacyLevel: 1,
        ),
      );
      await vault.sealWaitingNow();
    });
    expect(VaultEntries.contains('v1'), isTrue);
  }

  screenTest('locking closes an open vault entry and a dialog over it', (
    tester,
  ) async {
    KeyboardVisibilityTesting.setVisibilityForTesting(false);
    await vaultEntry(tester);
    await host(tester, const Scaffold(body: Text('home')));
    Get.to(() => const Scaffold(body: Journal(entryId: 'v1')));
    await settle(tester);
    expect(find.byType(Journal), findsOneWidget);
    showDialog<void>(
      context: tester.element(find.byType(Journal)),
      builder: (_) => const AlertDialog(title: Text('over it')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('over it'), findsOneWidget);

    await tester.runAsync(vault.lock);
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('over it'), findsNothing);
    expect(find.byType(Journal), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  screenTest('locking closes the media viewer showing a vault photo', (
    tester,
  ) async {
    await vaultEntry(tester, photo: true);
    await host(tester, const Scaffold(body: Text('home')));
    Get.to(
      () => MediaCarousel(
        mediaList: [
          {
            'type': MediaType.image,
            'path': '${h.dir.path}/media/images/p.jpg',
            'entryId': 'v1',
          },
        ],
      ),
    );
    await settle(tester);
    expect(find.byType(MediaCarousel), findsOneWidget);
    await tester.runAsync(vault.lock);
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(MediaCarousel), findsNothing);
    expect(find.text('home'), findsOneWidget);
  });

  screenTest('the .zip export asks about vault entries while unlocked; '
      'Cancel exports nothing', (tester) async {
    await setUpVault(tester);
    await host(tester, const ImportExportScreen());
    await tester.tap(find.text('Export Chirp Journal (.zip)'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Before you export'), findsOneWidget);
    expect(find.text('Include vault entries'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Before you export'), findsNothing);
    expect(find.text('Creating .zip file'), findsNothing);
  });

  screenTest('turning on Always put rants in the vault with no vault opens '
      'setup; backing out leaves it off', (tester) async {
    await host(tester, const AppearanceScreen());
    final label = find.text('Always put rants in the vault');
    await tester.scrollUntilVisible(label, 200);
    await tester.ensureVisible(label);
    await tester.pump();
    await tester.tap(label);
    await settle(tester);
    expect(find.text('Choose a PIN'), findsOneWidget);
    await tester.pageBack();
    await settle(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(appData.value.alwaysPrivateRants, isFalse);
    expect(find.text('Always put tea in the vault'), findsOneWidget);
  });

  screenTest('the drawer has no Private item', (tester) async {
    final search = SearchController();
    await host(tester, Scaffold(drawer: AppDrawers().mainDrawer(search)));
    final state = tester.state<ScaffoldState>(find.byType(Scaffold));
    state.openDrawer();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Moods'), findsOneWidget);
    expect(find.text('Private'), findsNothing);
  });
}
