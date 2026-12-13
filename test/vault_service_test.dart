import 'dart:async';
import 'dart:io';

import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/services/vault/vault_crypto.dart';
import 'package:chirp_journal/services/vault/vault_entries.dart';
import 'package:chirp_journal/services/vault/vault_key_record.dart';
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/services/vault/vault_stub.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// A timer the test fires by hand.
class _FakeTimer implements Timer {
  _FakeTimer(this.duration, this.callback);
  final Duration duration;
  final void Function() callback;
  bool cancelled = false;

  void fire() {
    if (!cancelled) callback();
  }

  @override
  void cancel() => cancelled = true;

  @override
  bool get isActive => !cancelled;

  @override
  int get tick => 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late VaultService vault;
  late DateTime now;
  late List<_FakeTimer> timers;

  File media(String folder, String name) =>
      File('${tempDir.path}/media/$folder/$name');

  File makeMedia(String folder, String name) => media(folder, name)
    ..createSync(recursive: true)
    ..writeAsStringSync('bytes of $name');

  JournalModel entry(
    String id, {
    int privacy = 0,
    String text = 'hello',
    List<String> images = const [],
    String? kind,
  }) => JournalModel(
    id: id,
    json: '[{"insert":"$text\\n"}]',
    timestamp: DateTime(2026, 12, 9, 9),
    images: images,
    privacyLevel: privacy,
    kind: kind,
  );

  VaultService newService() => VaultService()
    ..clock = (() => now)
    ..pinIterations = 1000
    ..startTimer = (duration, callback) {
      final timer = _FakeTimer(duration, callback);
      timers.add(timer);
      return timer;
    };

  _FakeTimer? liveTimer(Duration d) =>
      timers.where((t) => !t.cancelled && t.duration == d).lastOrNull;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vault_service_test');
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    appData.value = AppData()..directory = tempDir.path;
    DraftEntries.reset();
    now = DateTime(2026, 12, 13, 12);
    timers = [];
    Hive.init(tempDir.path);
    Hive.registerAdapter(JournalModelAdapter(), override: true);
    Hive.registerAdapter(AppDataAdapter(), override: true);
    journalBox = await Hive.openBox<JournalModel>('journal_entries_uid-1');
    appDataBox = await Hive.openBox<AppData>('AppData');
    Get.put<SyncService>(_Sync());
    Get.put<JournalEntriesController>(_Entries());
    vault = newService();
    VaultService.instance = vault;
    await vault.open('uid-1');
  });

  tearDown(() async {
    await vault.close();
    VaultEntries.close();
    VaultMediaQueue.cancel();
    Get.delete<JournalEntriesController>(force: true);
    Get.reset();
    allJournalEntries.clear();
    journalEntriesList.clear();
    clipEntriesList.clear();
    selectedEntryId.value = '';
    await Hive.deleteFromDisk();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('a new account has no vault', () {
    expect(vault.state.value, VaultState.none);
  });

  test('setUp then lock then unlockWithPin opens the same entries', () async {
    await journalBox.put('w', entry('w', privacy: 1, text: 'was private'));
    await journalBox.put('a', entry('a'));
    final code = await vault.setUp('482913');

    expect(code, matches(RegExp(r'^[0-9A-Z]{4}(-[0-9A-Z]{4}){5}$')));
    expect(vault.state.value, VaultState.unlocked);
    expect(journalBox.get('w')!.isVaultStub, isTrue);
    expect(journalEntriesList.map((e) => e.id).toSet(), {'a', 'w'});

    await vault.lock();
    expect(vault.state.value, VaultState.locked);
    expect(journalEntriesList.map((e) => e.id), ['a']);
    expect(VaultEntries.isOpen, isFalse);
    expect(vault.keyForTest, isNull);

    expect(await vault.unlockWithPin('482913'), UnlockResult.ok);
    expect(findEntry('w')!.json, contains('was private'));
    expect(journalEntriesList.map((e) => e.id).toSet(), {'a', 'w'});
  });

  test('the record is kept per account and survives a restart', () async {
    await vault.setUp('482913');
    await vault.close();
    final again = newService();
    await again.open('uid-1');
    expect(again.state.value, VaultState.locked);
    expect(await again.unlockWithPin('482913'), UnlockResult.ok);
    await again.close();

    final other = newService();
    await other.open('uid-2');
    expect(other.state.value, VaultState.none);
    await other.close();
  });

  test('the phone PIN plays no part: only the vault PIN unlocks', () async {
    await vault.setUp('482913');
    await vault.lock();
    // A phone PIN of four digits is not even a vault PIN.
    expect(await vault.unlockWithPin('1234'), UnlockResult.wrong);
    expect(await vault.unlockWithPin('123456'), UnlockResult.wrong);
    expect(vault.state.value, VaultState.locked);
    expect(await vault.unlockWithPin('482913'), UnlockResult.ok);
  });

  test('5 wrong PINs make you wait 30 s, the 6th 60 s, and the wait survives '
      'a restart', () async {
    await vault.setUp('482913');
    await vault.lock();
    for (var i = 0; i < 4; i++) {
      expect(await vault.unlockWithPin('000000'), UnlockResult.wrong);
      expect(vault.waitLeft, Duration.zero);
    }
    expect(await vault.unlockWithPin('000000'), UnlockResult.wrong);
    expect(vault.waitLeft, const Duration(seconds: 30));

    now = now.add(const Duration(seconds: 31));
    expect(await vault.unlockWithPin('000000'), UnlockResult.wrong);
    expect(vault.waitLeft, const Duration(seconds: 60));

    await vault.close();
    vault = newService();
    VaultService.instance = vault;
    await vault.open('uid-1');
    expect(vault.waitLeft, const Duration(seconds: 60));
    expect(await vault.unlockWithPin('482913'), UnlockResult.waiting);
  });

  test('a right PIN during a wait is refused with waiting', () async {
    await vault.setUp('482913');
    await vault.lock();
    for (var i = 0; i < 5; i++) {
      await vault.unlockWithPin('000000');
    }
    expect(await vault.unlockWithPin('482913'), UnlockResult.waiting);
    expect(vault.state.value, VaultState.locked);
    now = now.add(const Duration(seconds: 30));
    expect(await vault.unlockWithPin('482913'), UnlockResult.ok);
    // A right PIN clears the count.
    await vault.lock();
    expect(await vault.unlockWithPin('000000'), UnlockResult.wrong);
    expect(vault.waitLeft, Duration.zero);
  });

  test('recovery code sets a new PIN; the old PIN stops working', () async {
    final code = await vault.setUp('482913');
    await vault.lock();
    expect(
      await vault.unlockWithRecovery('AAAA-AAAA-AAAA-AAAA-AAAA-AAAA', '555555'),
      UnlockResult.wrong,
    );
    expect(
      await vault.unlockWithRecovery(code.toLowerCase(), '555555'),
      UnlockResult.ok,
    );
    expect(vault.state.value, VaultState.unlocked);
    await vault.lock();
    expect(await vault.unlockWithPin('482913'), UnlockResult.wrong);
    expect(await vault.unlockWithPin('555555'), UnlockResult.ok);
  });

  test('changePin and newRecoveryCode need the current PIN', () async {
    final oldCode = await vault.setUp('482913');
    expect(await vault.changePin('111111', '222222'), UnlockResult.wrong);
    expect(await vault.changePin('482913', '222222'), UnlockResult.ok);
    expect(await vault.newRecoveryCode('482913'), isNull);
    final code = await vault.newRecoveryCode('222222');
    expect(code, isNotNull);
    await vault.lock();
    expect(
      await vault.unlockWithRecovery(oldCode, '333333'),
      UnlockResult.wrong,
    );
    expect(await vault.unlockWithRecovery(code!, '333333'), UnlockResult.ok);
  });

  test('going to the background locks; inside away() it does not', () async {
    await vault.setUp('482913');
    final picked = Completer<String>();
    final result = vault.away(() => picked.future);
    vault.didChangeAppLifecycleState(AppLifecycleState.inactive);
    vault.didChangeAppLifecycleState(AppLifecycleState.hidden);
    vault.didChangeAppLifecycleState(AppLifecycleState.paused);
    await pumpEventQueue();
    expect(vault.state.value, VaultState.unlocked);
    vault.didChangeAppLifecycleState(AppLifecycleState.resumed);
    picked.complete('photo.jpg');
    expect(await result, 'photo.jpg');
    expect(vault.state.value, VaultState.unlocked);

    vault.didChangeAppLifecycleState(AppLifecycleState.inactive);
    expect(vault.state.value, VaultState.unlocked);
    vault.didChangeAppLifecycleState(AppLifecycleState.hidden);
    await vault.lock();
    expect(vault.state.value, VaultState.locked);
  });

  test('a picker the app runs as an outside screen does not lock', () async {
    await vault.setUp('482913');
    final picked = Completer<void>();
    final result = ExternalActivity.run(() => picked.future);
    vault.didChangeAppLifecycleState(AppLifecycleState.paused);
    await pumpEventQueue();
    expect(vault.state.value, VaultState.unlocked);
    vault.didChangeAppLifecycleState(AppLifecycleState.resumed);
    picked.complete();
    await result;
    expect(vault.state.value, VaultState.unlocked);
  });

  test('lock forgets decoded pictures, so none shows again', () async {
    await vault.setUp('482913');
    final cache = PaintingBinding.instance.imageCache;
    final completer = OneFrameImageStreamCompleter(
      Completer<ImageInfo>().future,
    );
    cache.putIfAbsent('vault photo', () => completer);
    expect(cache.containsKey('vault photo'), isTrue);
    await vault.lock();
    expect(cache.containsKey('vault photo'), isFalse);
  });

  test('away longer than the lock time locks on resume', () async {
    await vault.setUp('482913');
    final picked = Completer<void>();
    final result = vault.away(() => picked.future);
    vault.didChangeAppLifecycleState(AppLifecycleState.paused);
    now = now.add(const Duration(minutes: 6));
    vault.didChangeAppLifecycleState(AppLifecycleState.resumed);
    picked.complete();
    await result;
    await vault.lock(); // waits for the lock already running
    expect(vault.state.value, VaultState.locked);
  });

  test('idle for vaultLockMinutes locks; a touch resets the timer', () async {
    appData.value = appData.value..vaultLockMinutes = 1;
    await vault.setUp('482913');
    final first = liveTimer(const Duration(minutes: 1))!;
    vault.touch();
    expect(first.cancelled, isTrue);
    final second = liveTimer(const Duration(minutes: 1))!;
    expect(vault.state.value, VaultState.unlocked);
    second.fire();
    await vault.lock();
    expect(vault.state.value, VaultState.locked);
  });

  test('lock saves fresh typing in an open vault entry and leaves no '
      'decrypted file', () async {
    makeMedia('images', 'p.jpg');
    await journalBox.put(
      's',
      entry('s', privacy: 1, text: 'before', images: ['p.jpg']),
    );
    await vault.setUp('482913');
    await vault.lock();
    await vault.unlockWithPin('482913');
    await VaultMediaQueue.ready('p.jpg');
    expect(media('images', 'p.jpg').existsSync(), isTrue);

    // An editor with typing not saved yet, shown in the two-pane layout.
    final opened = findEntry('s')!;
    selectedEntryId.value = 's';
    var closed = false;
    final editor = VaultEditor(
      's',
      flush: () {
        opened.json = '[{"insert":"typed just now\\n"}]';
        JournalEntriesController.instance.saveEntriesToLocalStorage(opened);
      },
      close: () => closed = true,
    );
    vault.addEditor(editor);

    await vault.lock();
    vault.removeEditor(editor);

    expect(closed, isTrue);
    expect(selectedEntryId.value, '');
    expect(media('images', 'p.jpg').existsSync(), isFalse);
    expect(
      File('${media('images', 'p.jpg').path}_512_resized.jpg').existsSync(),
      isFalse,
    );
    expect(await DecryptedMedia.tracked(), isEmpty);
    expect(journalBox.get('s')!.isVaultStub, isTrue);

    await vault.unlockWithPin('482913');
    expect(findEntry('s')!.json, contains('typed just now'));
  });

  test('lock closes an editor whose vault entry another phone deleted while '
      'it was open', () async {
    await journalBox.put('s', entry('s', privacy: 1, text: 'secret'));
    await vault.setUp('482913');
    await vault.lock();
    await vault.unlockWithPin('482913');
    expect(VaultEntries.contains('s'), isTrue);
    var closed = false;
    final editor = VaultEditor('s', flush: () {}, close: () => closed = true);
    vault.addEditor(editor);

    // * A tombstone from another phone: sync drops the opened entry.
    final gone = journalBox.get('s')!..markDeleted(DateTime(2026, 12, 13));
    VaultEntries.reconcile([gone]);
    expect(VaultEntries.contains('s'), isFalse);

    await vault.lock();
    vault.removeEditor(editor);
    expect(closed, isTrue);
  });

  test('sign-out while unlocked locks and wipes; the other account keeps its '
      'stubs', () async {
    // Account 2's vault, made earlier, with a sealed entry and its photo.
    final otherCipher = await JournalCipher.fromJournalKey(newVaultKey());
    final otherBox = await Hive.openBox<JournalModel>('journal_entries_uid-2');
    final plainOther = entry('o', privacy: 2, text: 'theirs');
    final otherEnc = newEncryptedName();
    makeMedia('images', otherEnc);
    final sealed = await sealPayload(otherCipher, 'v-2', plainOther, {
      'o.jpg': (enc: otherEnc, kind: Filetype.image),
    });
    await otherBox.put(
      'o',
      makeStub(plainOther..images = ['o.jpg'], sealed, {
        'o.jpg': (enc: otherEnc, kind: Filetype.image),
      }, DateTime(2026)),
    );
    await otherBox.close();

    makeMedia('images', 'mine.jpg');
    await journalBox.put(
      's',
      entry('s', privacy: 1, text: 'mine', images: ['mine.jpg']),
    );
    await vault.setUp('482913');
    expect(media('images', 'mine.jpg').existsSync(), isTrue);

    await vault.close();

    expect(vault.state.value, VaultState.none);
    expect(VaultEntries.isOpen, isFalse);
    expect(media('images', 'mine.jpg').existsSync(), isFalse);
    expect(media('images', otherEnc).existsSync(), isTrue);
    final reopened = await Hive.openBox<JournalModel>('journal_entries_uid-2');
    expect(reopened.get('o')!.sealed, sealed);
    await reopened.close();

    // Opening another account while unlocked locks the first.
    await vault.open('uid-1');
    await vault.unlockWithPin('482913');
    expect(media('images', 'mine.jpg').existsSync(), isFalse);
    await VaultMediaQueue.ready('mine.jpg');
    expect(media('images', 'mine.jpg').existsSync(), isTrue);
    await vault.open('uid-2');
    expect(VaultEntries.isOpen, isFalse);
    expect(media('images', 'mine.jpg').existsSync(), isFalse);
  });

  test('sealWaitingNow skips entries open in an editor and tea awaiting its '
      'question', () async {
    await vault.setUp('482913');
    await journalBox.put('e', entry('e', privacy: 1));
    await journalBox.put('t', entry('t', privacy: 1, kind: 'tea'));
    await journalBox.put('w', entry('w', privacy: 1));
    final editor = VaultEditor('e', flush: () {}, close: () {});
    vault.addEditor(editor);
    vault.hold('t');

    await vault.sealWaitingNow();

    expect(journalBox.get('e')!.waitingForVault, isTrue);
    expect(journalBox.get('t')!.waitingForVault, isTrue);
    expect(journalBox.get('w')!.isVaultStub, isTrue);

    vault.removeEditor(editor);
    vault.release('t');
    await vault.sealWaitingNow();
    expect(journalBox.get('e')!.isVaultStub, isTrue);
    expect(journalBox.get('t')!.isVaultStub, isTrue);
  });

  test('a waiting entry saved while unlocked is sealed 2 s later', () async {
    await vault.setUp('482913');
    await journalBox.put('w', entry('w', privacy: 1));
    vault.waitingEntrySaved();
    final timer = liveTimer(const Duration(seconds: 2))!;
    expect(journalBox.get('w')!.waitingForVault, isTrue);
    timer.fire();
    await pumpEventQueue(times: 50);
    await VaultEntries.settle();
    expect(journalBox.get('w')!.isVaultStub, isTrue);
  });

  test('waiting entries stay plain until a vault exists, and are sealed at '
      'the next unlock', () async {
    await journalBox.put('w', entry('w', privacy: 1, text: 'later'));
    await vault.sealWaitingNow();
    expect(journalBox.get('w')!.waitingForVault, isTrue);
    await vault.setUp('482913');
    await vault.lock();
    await journalBox.put('x', entry('x', privacy: 1));
    await vault.sealWaitingNow();
    expect(journalBox.get('x')!.waitingForVault, isTrue);
    await vault.unlockWithPin('482913');
    expect(journalBox.get('x')!.isVaultStub, isTrue);
  });

  test('adoptRecord with an earlier vault retires ours and re-seals our stubs '
      'after both PINs', () async {
    makeMedia('images', 'p.jpg');
    await journalBox.put(
      's',
      entry('s', privacy: 1, text: 'made offline', images: ['p.jpg']),
    );
    await vault.setUp('111111');
    final mine = vault.record!;
    expect(vaultIdOf(journalBox.get('s')!.sealed!), mine.vaultId);

    // The other phone's vault, made a day earlier.
    final theirKey = newVaultKey();
    final pin = await wrapWithPin(theirKey, '222222', iterations: 1000);
    final theirs = VaultKeyRecord(
      vaultId: 'aaa-earlier',
      createdAt: mine.createdAt.subtract(const Duration(days: 1)),
      updatedAt: mine.createdAt.subtract(const Duration(days: 1)),
      pinSalt: pin.salt,
      pinIterations: pin.iterations,
      pinWrapped: pin.wrapped,
      recoveryWrapped: await wrapWithRecovery(
        theirKey,
        parseRecoveryCode(newRecoveryCode())!,
      ),
    );

    await vault.adoptRecord(theirs);
    expect(vault.state.value, VaultState.locked);
    expect(vault.record!.vaultId, 'aaa-earlier');
    expect(vault.hasRetired, isTrue);
    expect(await vault.unlockWithPin('111111'), UnlockResult.wrong);

    expect(await vault.unlockWithPin('222222'), UnlockResult.ok);
    expect(VaultEntries.otherVaultStubs, {'s'});
    expect(await vault.moveRetired('999999'), isFalse);
    expect(await vault.moveRetired('111111'), isTrue);

    expect(vault.hasRetired, isFalse);
    final stub = journalBox.get('s')!;
    expect(vaultIdOf(stub.sealed!), 'aaa-earlier');
    expect(VaultEntries.otherVaultStubs, isEmpty);
    expect(findEntry('s')!.json, contains('made offline'));
    expect(media('images', stub.images!.single).existsSync(), isTrue);

    await vault.lock();
    expect(await vault.unlockWithPin('222222'), UnlockResult.ok);
    expect(findEntry('s')!.json, contains('made offline'));
    await VaultMediaQueue.ready('p.jpg');
    expect(media('images', 'p.jpg').readAsStringSync(), 'bytes of p.jpg');
  });

  test('adoptRecord of the same vault takes the newer PIN; a later vault is '
      'ignored', () async {
    await vault.setUp('111111');
    final mine = vault.record!;
    final changed = VaultKeyRecord.fromJson(mine.toJson())!;
    final key = vault.keyForTest!;
    final pin = await wrapWithPin(key, '777777', iterations: 1000);
    changed
      ..pinSalt = pin.salt
      ..pinIterations = pin.iterations
      ..pinWrapped = pin.wrapped
      ..updatedAt = mine.updatedAt.add(const Duration(hours: 1));
    await vault.adoptRecord(changed);
    expect(vault.state.value, VaultState.unlocked);
    await vault.lock();
    expect(await vault.unlockWithPin('777777'), UnlockResult.ok);

    final later = VaultKeyRecord.fromJson({
      ...mine.toJson(),
      'vaultId': 'zzz-later',
      'createdAt': mine.createdAt
          .add(const Duration(days: 1))
          .toIso8601String(),
    })!;
    await vault.adoptRecord(later);
    expect(vault.record!.vaultId, mine.vaultId);
    expect(vault.hasRetired, isFalse);
  });

  group('VaultKeySyncStore', () {
    test('reads and adopts for its own account only', () async {
      final mine = VaultKeySyncStore('uid-1');
      final other = VaultKeySyncStore('uid-2');
      expect(mine.read(), isNull);

      await vault.setUp('482913');
      expect(mine.read()!.vaultId, vault.record!.vaultId);
      expect(other.read(), isNull);

      final key = newVaultKey();
      final pin = await wrapWithPin(key, '222222', iterations: 1000);
      final earlier = VaultKeyRecord(
        vaultId: 'aaa-earlier',
        createdAt: vault.record!.createdAt.subtract(const Duration(days: 1)),
        updatedAt: vault.record!.createdAt.subtract(const Duration(days: 1)),
        pinSalt: pin.salt,
        pinIterations: pin.iterations,
        pinWrapped: pin.wrapped,
        recoveryWrapped: 'r',
      );
      await other.write(earlier);
      expect(vault.record!.vaultId, isNot('aaa-earlier'));

      await mine.write(earlier);
      expect(vault.record!.vaultId, 'aaa-earlier');
      expect(vault.state.value, VaultState.locked);
    });

    test('a vault from another phone arrives on a phone with none', () async {
      final key = newVaultKey();
      final pin = await wrapWithPin(key, '222222', iterations: 1000);
      await VaultKeySyncStore('uid-1').write(
        VaultKeyRecord(
          vaultId: 'from-elsewhere',
          createdAt: DateTime.utc(2026, 5, 1),
          updatedAt: DateTime.utc(2026, 5, 1),
          pinSalt: pin.salt,
          pinIterations: pin.iterations,
          pinWrapped: pin.wrapped,
          recoveryWrapped: 'r',
        ),
      );
      expect(vault.state.value, VaultState.locked);
      expect(await vault.unlockWithPin('222222'), UnlockResult.ok);
      await expectLater(vault.setUp('111111'), throwsStateError);
    });
  });
}
