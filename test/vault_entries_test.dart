import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/services/vault/vault_crypto.dart';
import 'package:chirp_journal/services/vault/vault_entries.dart';
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/services/vault/vault_stub.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The real controller on a real Hive box, without the start-up work.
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

/// A cipher whose [failOnDecrypt]th file decryption corrupts its output,
/// so that encryptChecked's check fails there.
class _FlakyCipher implements JournalCipher {
  _FlakyCipher(this.inner, {this.failOnDecrypt = 0});
  final JournalCipher inner;
  final int failOnDecrypt;
  int decrypts = 0;

  @override
  Future<String> sealRecord(String id, List<int> plain) =>
      inner.sealRecord(id, plain);

  @override
  Future<List<int>> openRecord(String id, String sealed) =>
      inner.openRecord(id, sealed);

  @override
  Future<void> encryptFile(File source, File target) =>
      inner.encryptFile(source, target);

  @override
  Future<void> decryptFile(File source, File target) async {
    await inner.decryptFile(source, target);
    if (++decrypts == failOnDecrypt) {
      await target.writeAsString('corrupt', mode: FileMode.append);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  late JournalCipher cipher;
  late _Entries controller;
  late _Sync sync;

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
    List<String> audio = const [],
  }) => JournalModel(
    id: id,
    json: '[{"insert":"$text\\n"}]',
    timestamp: DateTime(2026, 12, 9, 9),
    images: images,
    audio: audio,
    privacyLevel: privacy,
    mood: 3,
    updatedAt: DateTime(2026, 12, 9, 9),
  );

  /// Puts [plain] (level 1) in the box and seals it while the vault is
  /// open.
  Future<void> sealIn(JournalModel plain) async {
    await journalBox.put(plain.id, plain);
    await VaultEntries.sealWaiting(journalBox.get(plain.id)!);
    // * VaultService compacts after sealing, so the plain record written
    // * while the entry waited doesn't stay in the box file.
    await journalBox.compact();
    await pumpEventQueue();
  }

  /// What VaultService.lock does with the pieces this test covers.
  Future<void> lock() async {
    await VaultEntries.settle();
    VaultMediaQueue.cancel();
    VaultEntries.close();
    await DecryptedMedia.wipe();
    controller.updateJournalEntriesList();
  }

  Future<void> unlock() async {
    VaultEntries.open(cipher, 'vault-1');
    await VaultEntries.openAll(journalBox.values);
    controller.updateJournalEntriesList();
    await VaultMediaQueue.idle;
  }

  bool boxHolds(String text) =>
      File(journalBox.path!).readAsStringSync(encoding: latin1).contains(text);

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vault_entries_test');
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    appData.value = AppData()..directory = tempDir.path;
    DraftEntries.reset();
    DecryptedMedia.useAccount('uid-1');
    Hive.init(tempDir.path);
    Hive.registerAdapter(JournalModelAdapter(), override: true);
    Hive.registerAdapter(AppDataAdapter(), override: true);
    journalBox = await Hive.openBox<JournalModel>('journal_entries_uid-1');
    appDataBox = await Hive.openBox<AppData>('AppData');
    sync = Get.put<SyncService>(_Sync()) as _Sync;
    controller = Get.put<JournalEntriesController>(_Entries()) as _Entries;
    cipher = await JournalCipher.fromJournalKey(newVaultKey());
    VaultEntries.open(cipher, 'vault-1');
  });

  tearDown(() async {
    VaultEntries.close();
    VaultMediaQueue.cancel();
    Get.delete<JournalEntriesController>(force: true);
    Get.reset();
    allJournalEntries.clear();
    journalEntriesList.clear();
    clipEntriesList.clear();
    compiledJournalEntriesList.clear();
    DraftEntries.reset();
    await Hive.deleteFromDisk();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('locked: stubs and waiting entries are in allJournalEntries but not '
      'journalEntriesList', () async {
    await journalBox.put('a', entry('a'));
    await sealIn(entry('s', privacy: 1, text: 'sealed secret'));
    await journalBox.put('w', entry('w', privacy: 1));
    await lock();

    expect(allJournalEntries.map((e) => e.id).toSet(), {'a', 's', 'w'});
    expect(journalEntriesList.map((e) => e.id), ['a']);
    expect(findEntry('s')!.isVaultStub, isTrue);
    expect(findEntry('s')!.json, isNull);
  });

  test('unlocked: opened entries replace stubs in both lists', () async {
    await journalBox.put('a', entry('a'));
    await sealIn(entry('s', privacy: 1, text: 'sealed secret'));
    await journalBox.put('w', entry('w', privacy: 1));
    await lock();
    await unlock();

    final opened = allJournalEntries.firstWhere((e) => e.id == 's');
    expect(opened.isVaultStub, isFalse);
    expect(opened.inVault, isTrue);
    expect(opened.json, contains('sealed secret'));
    expect(journalEntriesList.map((e) => e.id).toSet(), {'a', 's'});
    expect(findEntry('s'), same(VaultEntries.get('s')));
    expect(VaultEntries.contains('s'), isTrue);
  });

  test('saving an opened entry re-seals it and bumps updatedAt; the box '
      'never holds its text', () async {
    await sealIn(entry('s', privacy: 1, text: 'first words'));
    final opened = findEntry('s')!;
    final stubBefore = journalBox.get('s')!;
    opened.json = '[{"insert":"brand new secret\\n"}]';
    final before = DateTime.now();

    await controller.saveEntriesToLocalStorage(opened);
    await pumpEventQueue();

    final stub = journalBox.get('s')!;
    expect(stub.isVaultStub, isTrue);
    expect(stub.sealed, isNot(stubBefore.sealed));
    expect(stub.json, isNull);
    expect(stub.updatedAt.isBefore(before), isFalse);
    expect(boxHolds('brand new secret'), isFalse);
    expect(boxHolds('first words'), isFalse);
    expect(sync.scheduled, greaterThan(0));

    await lock();
    await unlock();
    expect(findEntry('s')!.json, contains('brand new secret'));
  });

  test('new media on an opened entry is encrypted and listed by enc name in '
      'the stub', () async {
    await sealIn(entry('s', privacy: 1));
    final opened = findEntry('s')!;
    makeMedia('images', 'new.jpg');
    opened.images = [...?opened.images, 'new.jpg'];

    await controller.saveEntriesToLocalStorage(opened);
    await pumpEventQueue();

    final stub = journalBox.get('s')!;
    expect(stub.images, hasLength(1));
    expect(stub.images!.single, matches(RegExp(r'^v_[0-9a-f]{32}\.cjm$')));
    final enc = media('images', stub.images!.single);
    expect(enc.existsSync(), isTrue);
    final back = File('${tempDir.path}/check');
    await cipher.decryptFile(enc, back);
    expect(back.readAsStringSync(), 'bytes of new.jpg');
    // The plain copy stays while unlocked, and goes on lock.
    final tracked = (await DecryptedMedia.tracked()).map((t) => t.name);
    expect(tracked, contains('new.jpg'));
  });

  test('removing media deletes its .cjm', () async {
    makeMedia('images', 'p.jpg');
    await sealIn(entry('s', privacy: 1, images: ['p.jpg']));
    final enc = journalBox.get('s')!.images!.single;
    expect(media('images', enc).existsSync(), isTrue);

    await controller.removeMediaFromEntry(
      entryId: 's',
      mediaList: [
        {MediaType.image: 'p.jpg'},
      ],
    );
    await pumpEventQueue();

    expect(journalBox.get('s')!.images, isEmpty);
    expect(media('images', enc).existsSync(), isFalse);
    expect(media('images', 'p.jpg').existsSync(), isFalse);
    expect(findEntry('s')!.images, isEmpty);
  });

  test('sealWaiting turns a level-1 entry into a stub and keeps the plain '
      'files as tracked copies', () async {
    makeMedia('images', 'p.jpg');
    makeMedia('audio', 'n.m4a');
    await sealIn(
      entry(
        's',
        privacy: 1,
        text: 'tea secret',
        images: ['p.jpg'],
        audio: ['n.m4a'],
      ),
    );

    final stub = journalBox.get('s')!;
    expect(stub.isVaultStub, isTrue);
    expect(stub.json, isNull);
    expect(stub.mood, isNull);
    expect(boxHolds('tea secret'), isFalse);
    expect(media('images', stub.images!.single).existsSync(), isTrue);
    expect(media('audio', stub.audio!.single).existsSync(), isTrue);
    expect(media('images', 'p.jpg').existsSync(), isTrue);
    final tracked = (await DecryptedMedia.tracked()).map((t) => t.name);
    expect(tracked.toSet(), {'p.jpg', 'n.m4a'});
    expect(findEntry('s')!.json, contains('tea secret'));
    expect(findEntry('s')!.privacyLevel, 2);
    expect(journalEntriesList.map((e) => e.id), contains('s'));

    await DecryptedMedia.wipe();
    expect(media('images', 'p.jpg').existsSync(), isFalse);
    expect(media('audio', 'n.m4a').existsSync(), isFalse);
  });

  test('sealWaiting that fails part way leaves the entry and every plain file '
      'as they were', () async {
    VaultEntries.open(_FlakyCipher(cipher, failOnDecrypt: 2), 'vault-1');
    makeMedia('images', 'p1.jpg');
    makeMedia('images', 'p2.jpg');
    makeMedia('audio', 'n.m4a');
    final plain = entry(
      'w',
      privacy: 1,
      text: 'keep me',
      images: ['p1.jpg', 'p2.jpg'],
      audio: ['n.m4a'],
    );
    await journalBox.put('w', plain);

    await expectLater(
      VaultEntries.sealWaiting(journalBox.get('w')!),
      throwsA(isA<VaultMediaException>()),
    );
    await pumpEventQueue();

    final still = journalBox.get('w')!;
    expect(still.sealed, isNull);
    expect(still.privacyLevel, 1);
    expect(still.json, contains('keep me'));
    expect(still.images, ['p1.jpg', 'p2.jpg']);
    expect(still.hiddenByVault, isTrue);
    for (final f in ['p1.jpg', 'p2.jpg']) {
      expect(media('images', f).readAsStringSync(), 'bytes of $f');
    }
    expect(media('audio', 'n.m4a').existsSync(), isTrue);
    final leftovers = Directory('${tempDir.path}/media')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.contains('.cjm'));
    expect(leftovers, isEmpty);
    expect(await DecryptedMedia.tracked(), isEmpty);
    expect(VaultEntries.contains('w'), isFalse);
  });

  test(
    'takeOut gives back the plain entry and deletes the .cjm files',
    () async {
      makeMedia('images', 'p.jpg');
      await sealIn(entry('s', privacy: 1, text: 'out', images: ['p.jpg']));
      final enc = journalBox.get('s')!.images!.single;
      await lock();
      expect(media('images', 'p.jpg').existsSync(), isFalse);
      await unlock();
      expect(media('images', 'p.jpg').existsSync(), isTrue);

      await VaultEntries.takeOut(findEntry('s')!);
      await pumpEventQueue();

      final back = journalBox.get('s')!;
      expect(back.privacyLevel, 0);
      expect(back.sealed, isNull);
      expect(back.json, contains('out'));
      expect(back.images, ['p.jpg']);
      expect(media('images', enc).existsSync(), isFalse);
      expect(media('images', 'p.jpg').readAsStringSync(), 'bytes of p.jpg');
      expect(VaultEntries.contains('s'), isFalse);
      expect(await DecryptedMedia.tracked(), isEmpty);
      expect(journalEntriesList.map((e) => e.id), contains('s'));

      // Locking now leaves the plain photo alone.
      await DecryptedMedia.wipe();
      expect(media('images', 'p.jpg').existsSync(), isTrue);
    },
  );

  test('saving an opened entry with privacyLevel 0 takes it out', () async {
    await sealIn(entry('s', privacy: 1, text: 'kept tea'));
    final opened = findEntry('s')!..privacyLevel = 0;
    await controller.saveEntriesToLocalStorage(opened);
    await pumpEventQueue();
    expect(journalBox.get('s')!.sealed, isNull);
    expect(journalBox.get('s')!.privacyLevel, 0);
    expect(journalBox.get('s')!.json, contains('kept tea'));
    expect(VaultEntries.contains('s'), isFalse);
  });

  test(
    'deleting an opened entry tombstones the stub and deletes its media',
    () async {
      makeMedia('images', 'p.jpg');
      await sealIn(entry('s', privacy: 1, images: ['p.jpg']));
      final enc = journalBox.get('s')!.images!.single;

      await controller.deleteEntry(id: 's');
      await pumpEventQueue();

      final tomb = journalBox.get('s')!;
      expect(tomb.isDeleted, isTrue);
      expect(tomb.sealed, isNull);
      expect(tomb.images, isEmpty);
      expect(media('images', enc).existsSync(), isFalse);
      expect(media('images', 'p.jpg').existsSync(), isFalse);
      expect(VaultEntries.contains('s'), isFalse);
      expect(allJournalEntries.map((e) => e.id), isNot(contains('s')));
    },
  );

  test('stubs from another vault id stay closed and are listed in '
      'otherVaultStubs', () async {
    final other = await JournalCipher.fromJournalKey(newVaultKey());
    final plain = entry('o', privacy: 2, text: 'other vault');
    final sealed = await sealPayload(other, 'vault-0', plain, const {});
    await journalBox.put(
      'o',
      makeStub(plain, sealed, const {}, DateTime(2026)),
    );
    await lock();
    await unlock();

    expect(VaultEntries.contains('o'), isFalse);
    expect(VaultEntries.otherVaultStubs, {'o'});
    expect(journalEntriesList.map((e) => e.id), isNot(contains('o')));
  });

  test('a stub synced in while unlocked opens by itself', () async {
    final plain = entry('n', privacy: 2, text: 'from my other phone');
    final sealed = await sealPayload(cipher, 'vault-1', plain, const {});
    await journalBox.put(
      'n',
      makeStub(plain, sealed, const {}, DateTime(2026)),
    );
    await pumpEventQueue();
    await pumpEventQueue();

    expect(VaultEntries.contains('n'), isTrue);
    expect(findEntry('n')!.json, contains('from my other phone'));
    expect(journalEntriesList.map((e) => e.id), contains('n'));
  });

  test(
    'a save after the vault locked never writes vault text to the box',
    () async {
      await sealIn(entry('s', privacy: 1, text: 'first'));
      final opened = findEntry('s')!;
      await lock();
      opened.json = '[{"insert":"typed after lock\\n"}]';
      await controller.saveEntriesToLocalStorage(opened);
      await pumpEventQueue();
      expect(journalBox.get('s')!.isVaultStub, isTrue);
      expect(boxHolds('typed after lock'), isFalse);
    },
  );

  test(
    'decrypted copies of opened entries are not deleted as unused',
    () async {
      makeMedia('images', 'p.jpg');
      await sealIn(entry('s', privacy: 1, images: ['p.jpg']));
      media('images', 'p.jpg').setLastModifiedSync(DateTime(2020));
      makeMedia('images', 'orphan.jpg').setLastModifiedSync(DateTime(2020));

      await controller.deleteUnusedMedia(
        olderThan: DateTime.now().subtract(const Duration(days: 1)),
      );

      expect(media('images', 'p.jpg').existsSync(), isTrue);
      expect(media('images', 'orphan.jpg').existsSync(), isFalse);
      final enc = journalBox.get('s')!.images!.single;
      expect(media('images', enc).existsSync(), isTrue);
    },
  );
}
