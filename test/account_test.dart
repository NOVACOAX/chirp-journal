import 'dart:convert';

import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/sync/server_client.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ServerSession', () {
    final session = ServerSession(
      url: Uri.parse('https://journal.example.com'),
      username: 'Ada@Example.com',
      token: 'tok',
      journalKey: List.filled(32, 7),
      authKey: List.filled(32, 9),
      kdf: KdfParams(salt: List.filled(16, 1), iterations: 310000),
    );

    test('keeps the password keys through storage', () {
      final back = ServerSession.fromJson(
        jsonDecode(jsonEncode(session.toJson())),
      )!;
      expect(back.authKey, session.authKey);
      expect(back.kdf!.salt, session.kdf!.salt);
      expect(back.kdf!.iterations, 310000);
      expect(back.journalKey, session.journalKey);
    });

    test('reads sessions saved before password keys were kept', () {
      final json = session.toJson()
        ..remove('authKey')
        ..remove('salt')
        ..remove('iterations');
      final back = ServerSession.fromJson(json)!;
      expect(back.authKey, isNull);
      expect(back.kdf, isNull);
    });

    test('matches its email without case or spaces', () {
      expect(session.isFor(' ada@example.COM '), isTrue);
      expect(session.isFor('bob@example.com'), isFalse);
      expect(session.isFor(null), isFalse);
    });

    test('copyWith keeps the journal key', () {
      final next = session.copyWith(token: 'new', authKey: [1]);
      expect(next.token, 'new');
      expect(next.authKey, [1]);
      expect(next.journalKey, session.journalKey);
      expect(next.username, session.username);
    });
  });

  group('ServerProfile', () {
    test('seals and opens with the journal key only', () async {
      final key = randomBytes(32);
      final profile = ServerProfile(
        localId: 'uid',
        userName: 'Ada',
        email: 'ada@example.com',
        photo: [255, 216, 255],
        driveBackup: true,
        backupMedia: false,
      );
      final sealed = await profile.seal(key);
      expect(sealed, isNot(contains('Ada')));

      final opened = await ServerProfile.open(sealed, key);
      expect(opened!.toJson(), profile.toJson());

      await expectLater(
        ServerProfile.open(sealed, randomBytes(32)),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
      expect(await ServerProfile.open(null, key), isNull);
    });

    test('copyWith changes only what is given', () {
      final profile = ServerProfile(localId: 'uid', userName: 'A', photo: [1]);
      expect(profile.copyWith(driveBackup: true).photo, [1]);
      expect(profile.copyWith(removePhoto: true).photo, isNull);
      expect(profile.copyWith(userName: 'B').localId, 'uid');
    });

    test('keeps the Chirp link through sealing and edits', () async {
      final key = randomBytes(32);
      final linked = ServerProfile(localId: 'fb-uid', chirpUid: 'fb-uid');
      final opened = await ServerProfile.open(await linked.seal(key), key);
      expect(opened!.chirpUid, 'fb-uid');
      expect(opened.copyWith(userName: 'Ada').chirpUid, 'fb-uid');
      expect(
        ServerProfile(localId: 'srv-1').toJson(),
        isNot(contains('chirpUid')),
      );
    });

    test('ignores profiles without a journal id', () {
      expect(ServerProfile.fromJson({'userName': 'x'}), isNull);
      expect(ServerProfile.fromJson('nope'), isNull);
    });
  });

  group('LinkedServer', () {
    test('round-trips as saved on the Firestore doc', () {
      final server = LinkedServer(
        Uri.parse('https://journal.example.com:10002'),
        'ada@example.com',
      );
      expect(LinkedServer.fromJson(server.toJson()), server);
    });

    test('ignores anything that is not a saved server', () {
      expect(LinkedServer.fromJson(null), isNull);
      expect(LinkedServer.fromJson({'url': 'https://x.test'}), isNull);
      expect(
        LinkedServer.fromJson({'url': 'no scheme', 'username': 'a'}),
        isNull,
      );
    });
  });
}
