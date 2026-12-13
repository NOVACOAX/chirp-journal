// Runs the app's sync against a real Chirp Journal server. Skipped unless
// CHIRP_TEST_SERVER points at an empty server started in multi-user mode:
//
//   CHIRP_DATA_DIR=$(mktemp -d) CHIRP_MODE=multi CHIRP_PORT=18080 \
//     ../chirp-journal-server/build/bundle/bin/server &
//   CHIRP_TEST_SERVER=http://localhost:18080 \
//     flutter test test/server_sync_integration_test.dart
@Tags(['integration'])
library;

import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/sync/server_client.dart';
import 'package:chirp_journal/services/sync/server_sync_backend.dart';
import 'package:chirp_journal/services/sync/sync_backend.dart';
import 'package:chirp_journal/services/sync/sync_engine.dart';
import 'package:chirp_journal/services/vault/vault_key_record.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sync_engine_test.dart'
    show
        MemoryBadges,
        MemoryEntries,
        MemoryLetGo,
        MemoryState,
        MemoryVaultKey,
        DirMedia;

void main() {
  // * An environment variable on the Mac, a --dart-define on a phone.
  const defined = String.fromEnvironment('CHIRP_TEST_SERVER');
  final server = defined.isNotEmpty
      ? defined
      : Platform.environment['CHIRP_TEST_SERVER'];
  final skip = server == null ? 'Set CHIRP_TEST_SERVER to run' : null;

  late Directory root;
  setUp(() async => root = await Directory.systemTemp.createTemp('srv_sync'));
  tearDown(() => root.deleteSync(recursive: true));

  test(
    'two phones sync entries and media through the server',
    () async {
      final url = parseServerUrl(server!);
      final username = 'it${DateTime.now().microsecondsSinceEpoch}';

      final info = await ServerClient(url).info();
      expect(info.signupOpen, isTrue);

      final aClient = ServerClient(url);
      final aSession = await aClient.register(
        username: username,
        password: 'correct horse battery',
        deviceName: 'Phone A',
      );
      final bClient = ServerClient(url);
      final bSession = await bClient.login(
        username: username,
        password: 'correct horse battery',
        deviceName: 'Phone B',
      );
      expect(bSession.journalKey, aSession.journalKey);

      await expectLater(
        ServerClient(
          url,
        ).login(username: username, password: 'wrong', deviceName: 'x'),
        throwsA(isA<ServerException>().having((e) => e.status, 'status', 401)),
      );

      Future<SyncEngine> phone(
        String name,
        ServerClient client,
        ServerSession session,
        MemoryEntries entries,
      ) async => SyncEngine(
        backend: ServerSyncBackend(
          client,
          await JournalCipher.fromJournalKey(session.journalKey),
          tempDir: Directory('${root.path}/tmp'),
        ),
        entries: entries,
        media: DirMedia(Directory('${root.path}/$name')),
        state: MemoryState(),
        hashes: MemoryState(),
        deviceId: name,
        deviceName: name,
      );

      final aEntries = MemoryEntries(), bEntries = MemoryEntries();
      final video = File('${root.path}/a/image/big.jpg');
      await video.parent.create(recursive: true);
      // * Over two encryption chunks.
      await video.writeAsBytes(List.generate(2500000, (i) => i % 251));
      aEntries.map['e1'] = JournalModel(
        id: 'e1',
        json: 'secret beach day',
        images: ['big.jpg'],
        timestamp: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 5, 1),
      );

      final a = await phone('a', aClient, aSession, aEntries);
      final b = await phone('b', bClient, bSession, bEntries);
      final pushed = await a.run();
      final pulled = await b.run();

      expect(pushed.pushed, 1);
      expect(pushed.uploaded, 1);
      expect(pulled.downloaded, 1);
      expect(bEntries.get('e1')!.json, 'secret beach day');
      expect(
        await File('${root.path}/b/image/big.jpg').readAsBytes(),
        await video.readAsBytes(),
      );

      // * What the server holds is not readable.
      final raw = await ServerClient(url, token: aSession.token).records(null);
      final stored = raw.records.single;
      expect(stored['id'], isNot('e1'));
      expect(stored['data'], isNot(contains('beach')));

      // * A deletion on b reaches a.
      bEntries.map['e1']!.markDeleted(DateTime(2026, 5, 2));
      await b.run();
      await a.run();
      expect(aEntries.get('e1')!.isDeleted, isTrue);

      final devices = await ServerClient(url, token: aSession.token).devices();
      expect({for (final d in devices) d['id']}, {'a', 'b'});
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('the let-go log merges across phones as one sealed record', () async {
    final url = parseServerUrl(server!);
    final username = 'lg${DateTime.now().microsecondsSinceEpoch}';
    final session = await ServerClient(
      url,
    ).register(username: username, password: 'pw pw pw pw', deviceName: 'A');
    final cipher = await JournalCipher.fromJournalKey(session.journalKey);

    SyncEngine phone(String name, MemoryLetGo letGo, DateTime now) =>
        SyncEngine(
          backend: ServerSyncBackend(
            ServerClient(url, token: session.token),
            cipher,
            tempDir: Directory('${root.path}/tmp'),
          ),
          entries: MemoryEntries(),
          media: DirMedia(Directory('${root.path}/$name')),
          state: MemoryState(),
          hashes: MemoryState(),
          deviceId: name,
          deviceName: name,
          letGo: letGo,
          clock: () => now,
        );

    final aLog = MemoryLetGo()..times = {1, 2};
    final bLog = MemoryLetGo()..times = {3};
    final a = phone('a', aLog, DateTime(2026, 6, 1, 12));
    // * b's clock is behind: its write must still land.
    final b = phone('b', bLog, DateTime(2026, 5, 1, 12));
    await a.run();
    await b.run();
    await a.run();

    expect(aLog.times, {1, 2, 3});
    expect(bLog.times, {1, 2, 3});

    final raw = await ServerClient(url, token: session.token).records(null);
    final stored = raw.records.single;
    expect(stored['id'], cipher.recordId(letGoRecordId));
    expect(stored['id'], isNot(letGoRecordId));
    expect(stored['data'], isNot(contains('letgo')));
  }, skip: skip);

  test('earned badges merge across phones as one sealed record', () async {
    final url = parseServerUrl(server!);
    final username = 'bd${DateTime.now().microsecondsSinceEpoch}';
    final session = await ServerClient(
      url,
    ).register(username: username, password: 'pw pw pw pw', deviceName: 'A');
    final cipher = await JournalCipher.fromJournalKey(session.journalKey);

    SyncEngine phone(String name, MemoryBadges badges, DateTime now) =>
        SyncEngine(
          backend: ServerSyncBackend(
            ServerClient(url, token: session.token),
            cipher,
            tempDir: Directory('${root.path}/tmp'),
          ),
          entries: MemoryEntries(),
          media: DirMedia(Directory('${root.path}/$name')),
          state: MemoryState(),
          hashes: MemoryState(),
          deviceId: name,
          deviceName: name,
          badges: badges,
          clock: () => now,
        );

    final aBadges = MemoryBadges()..earned = {'entries-1': 100};
    final bBadges = MemoryBadges()..earned = {'entries-1': 50, 'moods-1': 200};
    final a = phone('a', aBadges, DateTime(2026, 6, 1, 12));
    // * b's clock is behind: its write must still land.
    final b = phone('b', bBadges, DateTime(2026, 5, 1, 12));
    await a.run();
    await b.run();
    await a.run();

    const both = {'entries-1': 50, 'moods-1': 200};
    expect(aBadges.earned, both);
    expect(bBadges.earned, both);

    final raw = await ServerClient(url, token: session.token).records(null);
    final stored = raw.records.single;
    expect(stored['id'], cipher.recordId(badgesRecordId));
    expect(stored['id'], isNot(badgesRecordId));
    expect(stored['data'], isNot(contains('badges')));
  }, skip: skip);

  test('vault key is pushed locked and read back; the earliest vault wins '
      'even from a phone whose clock is behind', () async {
    final url = parseServerUrl(server!);
    final username = 'vk${DateTime.now().microsecondsSinceEpoch}';
    final session = await ServerClient(
      url,
    ).register(username: username, password: 'pw pw pw pw', deviceName: 'A');
    final cipher = await JournalCipher.fromJournalKey(session.journalKey);

    VaultKeyRecord vault(String id, DateTime made) => VaultKeyRecord(
      vaultId: id,
      createdAt: made,
      updatedAt: made,
      pinSalt: List.filled(16, 1),
      pinIterations: 1000,
      pinWrapped: 'w-$id',
      recoveryWrapped: 'r-$id',
    );

    SyncEngine phone(String name, MemoryVaultKey key, DateTime now) =>
        SyncEngine(
          backend: ServerSyncBackend(
            ServerClient(url, token: session.token),
            cipher,
            tempDir: Directory('${root.path}/tmp'),
          ),
          entries: MemoryEntries(),
          media: DirMedia(Directory('${root.path}/$name')),
          state: MemoryState(),
          hashes: MemoryState(),
          deviceId: name,
          deviceName: name,
          vaultKey: key,
          clock: () => now,
        );

    final aKey = MemoryVaultKey()..record = vault('v-a', DateTime(2026, 5, 1));
    final bKey = MemoryVaultKey()..record = vault('v-b', DateTime(2026, 4, 1));
    await phone('a', aKey, DateTime(2026, 6, 1, 12)).run();
    await phone('b', bKey, DateTime(2026, 3, 1, 12)).run();
    await phone('a', aKey, DateTime(2026, 6, 1, 13)).run();

    expect(aKey.record!.vaultId, 'v-b');
    expect(bKey.record!.vaultId, 'v-b');
    final raw = await ServerClient(url, token: session.token).records(null);
    final stored = raw.records.single;
    expect(stored['id'], cipher.recordId(vaultKeyRecordId));
    expect(stored['data'], isNot(contains('vault-key')));
  }, skip: skip);

  test('a signed-out session reports ServerSignedOut', () async {
    final url = parseServerUrl(server!);
    final client = ServerClient(url);
    final session = await client.register(
      username: 'out${DateTime.now().microsecondsSinceEpoch}',
      password: 'pw pw pw pw',
      deviceName: 'x',
    );
    await client.logout();
    final backend = ServerSyncBackend(
      ServerClient(url, token: session.token),
      await JournalCipher.fromJournalKey(session.journalKey),
      tempDir: root,
    );

    await expectLater(backend.pull(null), throwsA(isA<ServerSignedOut>()));
  }, skip: skip);

  test('an app install keeps one session and can forget a device', () async {
    final url = parseServerUrl(server!);
    const install = '0123456789abcdef0123456789abcdef';
    final username = 'dev${DateTime.now().microsecondsSinceEpoch}';
    // * Signed up before sign-ins named the install.
    final old = await ServerClient(
      url,
    ).register(username: username, password: 'pw pw pw pw', deviceName: 'x');
    final again = await ServerClient(url).login(
      username: username,
      password: 'pw pw pw pw',
      deviceName: 'x',
      deviceId: install,
    );
    final client = ServerClient(url, token: old.token);

    expect(await client.claimSession(install, 'Pixel (debug)'), isTrue);
    await expectLater(
      ServerClient(url, token: again.token).devices(),
      throwsA(isA<ServerException>()),
    );

    await client.putDevice('old-id', 'Pixel', DateTime.now());
    await client.deleteDevice('old-id');
    await client.deleteDevice('old-id'); // * Already gone: no error.
    expect(await client.devices(), isEmpty);
  }, skip: skip);

  test(
    'a password change keeps the journal key; the profile round-trips',
    () async {
      final url = parseServerUrl(server!);
      final username = 'pw${DateTime.now().microsecondsSinceEpoch}@x.test';
      final client = ServerClient(url);
      final first = await client.register(
        username: username,
        password: 'first password 1',
        deviceName: 'Phone',
      );
      expect(first.authKey, isNotNull);
      expect(first.kdf, isNotNull);

      // * What the app does when Firebase's password changed: the stored
      // * auth key proves the old password.
      final changed = await client.changePassword(
        first,
        currentAuthKey: first.authKey!,
        newPassword: 'second password 2',
      );
      expect(changed.token, first.token, reason: 'this session stays');
      expect(changed.authKey, isNot(first.authKey));

      final again = await ServerClient(url).login(
        username: username.toUpperCase(),
        password: 'second password 2',
        deviceName: 'Other phone',
      );
      expect(again.journalKey, first.journalKey);
      expect(again.authKey, changed.authKey);
      await expectLater(
        ServerClient(url).login(
          username: username,
          password: 'first password 1',
          deviceName: 'x',
        ),
        throwsA(
          isA<ServerException>().having(
            (e) => e.code,
            'code',
            'bad_credentials',
          ),
        ),
      );

      // * The profile is sealed: the server only ever sees ciphertext.
      expect(await client.profile(), isNull);
      final profile = ServerProfile(
        localId: 'firebase-uid-123',
        userName: 'Ada',
        email: username,
        photo: [1, 2, 3],
        driveBackup: true,
      );
      await client.putProfile(await profile.seal(first.journalKey));
      final stored = await ServerClient(url, token: again.token).profile();
      expect(stored, isNot(contains('Ada')));
      final opened = await ServerProfile.open(stored, again.journalKey);
      expect(opened!.toJson(), profile.toJson());

      await client.deleteAccount(changed.authKey!);
      await expectLater(
        ServerClient(url).login(
          username: username,
          password: 'second password 2',
          deviceName: 'x',
        ),
        throwsA(isA<ServerException>()),
      );
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'a signed-out phone moves the server to a new password with its kept key',
    () async {
      final url = parseServerUrl(server!);
      final username = 'rk${DateTime.now().microsecondsSinceEpoch}@x.test';
      final client = ServerClient(url);
      final old = await client.register(
        username: username,
        password: 'old password 11',
        deviceName: 'Phone',
      );
      // * The server drops this phone's session (signed out elsewhere).
      await client.logout();

      final again = ServerClient(url);
      final fresh = await again.loginWithAuthKey(old, deviceName: 'Phone');
      expect(fresh.token, isNot(old.token));
      expect(fresh.journalKey, old.journalKey);
      await again.changePassword(
        fresh,
        currentAuthKey: old.authKey!,
        newPassword: 'new password 22',
      );

      final check = await ServerClient(url).login(
        username: username,
        password: 'new password 22',
        deviceName: 'Other phone',
      );
      expect(check.journalKey, old.journalKey);
    },
    skip: skip,
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test('server addresses', () {
    expect(
      parseServerUrl('journal.example.com/').toString(),
      'https://journal.example.com',
    );
    expect(parseServerUrl('http://192.168.1.4:8080').port, 8080);
    expect(() => parseServerUrl(''), throwsFormatException);
    expect(isInsecureRemote(Uri.parse('http://192.168.1.4:8080')), isFalse);
    expect(isInsecureRemote(Uri.parse('http://localhost:8080')), isFalse);
    expect(isInsecureRemote(Uri.parse('http://journal.example.com')), isTrue);
    expect(isInsecureRemote(Uri.parse('https://journal.example.com')), isFalse);
  });
}
