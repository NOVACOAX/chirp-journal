import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/services/vault/vault_biometric.dart';
import 'package:chirp_journal/services/vault/vault_crypto.dart';
import 'package:chirp_journal/services/vault/vault_entries.dart';
import 'package:chirp_journal/services/vault/vault_key_record.dart';
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Entries extends JournalEntriesController {
  @override
  // ignore: must_call_super
  void onInit() => updateJournalEntriesList();

  @override
  // ignore: must_call_super
  void onClose() {}
}

class _Sync extends SyncService {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}

  @override
  void scheduleSoon() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('chirp/vault');

  late Directory tempDir;
  late VaultService vault;
  late List<MethodCall> calls;

  /// What the phone's hardware key holds: the key `enable` was given.
  List<int>? stored;
  var available = true;
  var invalidated = false;
  var cancel = false;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vault_bio_test');
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    appData.value = AppData()..directory = tempDir.path;
    calls = [];
    stored = null;
    available = true;
    invalidated = false;
    cancel = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          final args = (call.arguments as Map?) ?? const {};
          switch (call.method) {
            case 'available':
              return available;
            case 'enable':
              stored = List<int>.from(args['key'] as List);
              return true;
            case 'unlock':
              if (invalidated) {
                throw PlatformException(code: 'invalidated');
              }
              if (cancel) return null;
              return stored == null ? null : Uint8List.fromList(stored!);
            case 'disable':
              stored = null;
              return null;
            case 'setSecure':
              return null;
          }
          return null;
        });
    Hive.init(tempDir.path);
    Hive.registerAdapter(JournalModelAdapter(), override: true);
    Hive.registerAdapter(AppDataAdapter(), override: true);
    journalBox = await Hive.openBox<JournalModel>('journal_entries_uid-1');
    Get.put<SyncService>(_Sync());
    Get.put<JournalEntriesController>(_Entries());
    vault = VaultService()..pinIterations = 1000;
    VaultService.instance = vault;
    await vault.open('uid-1');
  });

  tearDown(() async {
    await vault.close();
    VaultEntries.close();
    VaultMediaQueue.cancel();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    Get.reset();
    allJournalEntries.clear();
    journalEntriesList.clear();
    await Hive.deleteFromDisk();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  Iterable<String> methods() => calls.map((c) => c.method);

  test(
    'enableFingerprint refuses a wrong PIN and never calls enable',
    () async {
      await vault.setUp('482913');
      expect(await vault.enableFingerprint('111111'), isFalse);
      expect(methods(), isNot(contains('enable')));
      expect(vault.fingerprintOn.value, isFalse);

      expect(await vault.enableFingerprint('482913'), isTrue);
      expect(methods(), contains('enable'));
      expect(vault.fingerprintOn.value, isTrue);
      final enable = calls.lastWhere((c) => c.method == 'enable');
      expect((enable.arguments as Map)['uid'], 'uid-1');
    },
  );

  test('fingerprint is off until switched on', () async {
    await journalBox.put(
      's',
      JournalModel(id: 's', json: '[]', privacyLevel: 1),
    );
    await vault.setUp('482913');
    await vault.lock();
    expect(vault.fingerprintOn.value, isFalse);
    expect(await vault.unlockWithFingerprint(), UnlockResult.wrong);
    expect(methods(), isNot(contains('unlock')));
    expect(vault.state.value, VaultState.locked);
  });

  test('unlockWithFingerprint opens the vault with the returned key', () async {
    await journalBox.put(
      's',
      JournalModel(id: 's', json: '[{"insert":"secret\\n"}]', privacyLevel: 1),
    );
    await vault.setUp('482913');
    await vault.enableFingerprint('482913');
    await vault.lock();

    expect(await vault.unlockWithFingerprint(), UnlockResult.ok);
    expect(vault.state.value, VaultState.unlocked);
    expect(findEntry('s')!.json, contains('secret'));
  });

  test('a cancelled prompt leaves the vault locked', () async {
    await vault.setUp('482913');
    await vault.enableFingerprint('482913');
    await vault.lock();
    cancel = true;
    expect(await vault.unlockWithFingerprint(), UnlockResult.wrong);
    expect(vault.state.value, VaultState.locked);
    expect(vault.fingerprintOn.value, isTrue);
  });

  test(
    'an invalidated key turns the switch off and asks for the PIN',
    () async {
      await vault.setUp('482913');
      await vault.enableFingerprint('482913');
      await vault.lock();
      invalidated = true;

      expect(await vault.unlockWithFingerprint(), UnlockResult.wrong);
      expect(vault.fingerprintOn.value, isFalse);
      expect(methods(), contains('disable'));
      expect(vault.state.value, VaultState.locked);
      expect(await vault.unlockWithPin('482913'), UnlockResult.ok);
    },
  );

  test('a fingerprint copy of a retired vault is never used', () async {
    await vault.setUp('111111');
    await vault.enableFingerprint('111111');
    final mine = vault.record!;
    final theirKey = newVaultKey();
    final pin = await wrapWithPin(theirKey, '222222', iterations: 1000);
    await vault.adoptRecord(
      VaultKeyRecord(
        vaultId: 'aaa-earlier',
        createdAt: mine.createdAt.subtract(const Duration(days: 1)),
        updatedAt: mine.createdAt.subtract(const Duration(days: 1)),
        pinSalt: pin.salt,
        pinIterations: pin.iterations,
        pinWrapped: pin.wrapped,
        recoveryWrapped: 'x',
      ),
    );
    expect(vault.fingerprintOn.value, isFalse);
    expect(await vault.unlockWithFingerprint(), UnlockResult.wrong);
    expect(vault.state.value, VaultState.locked);
  });

  test('setSecure follows the vault state', () async {
    List<bool> secure() => [
      for (final c in calls)
        if (c.method == 'setSecure') (c.arguments as Map)['on'] as bool,
    ];
    await vault.setUp('482913');
    await pumpEventQueue();
    expect(secure().last, isTrue);
    await vault.lock();
    await pumpEventQueue();
    expect(secure().last, isFalse);
    await vault.unlockWithPin('482913');
    await pumpEventQueue();
    expect(secure().last, isTrue);
  });

  test('sign-out deletes this phone\'s fingerprint copy', () async {
    await vault.setUp('482913');
    await vault.enableFingerprint('482913');
    await vault.close();
    final disable = calls.lastWhere((c) => c.method == 'disable');
    expect((disable.arguments as Map)['uid'], 'uid-1');
    expect(stored, isNull);
  });

  test('VaultBiometric never throws when the channel is missing', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    expect(await VaultBiometric.available(), isFalse);
    await VaultBiometric.setSecure(true);
    await VaultBiometric.disable('uid-1');
  });
}
