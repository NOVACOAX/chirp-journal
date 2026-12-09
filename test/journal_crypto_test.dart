import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory temp;
  late JournalCipher cipher;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('journal_crypto');
    cipher = await JournalCipher.fromJournalKey(List.filled(32, 7));
  });

  tearDown(() => temp.deleteSync(recursive: true));

  group('password keys', () {
    final params = KdfParams(salt: List.filled(16, 1), iterations: 1000);

    test('are stable and split into two different keys', () async {
      final a = await derivePasswordKeys('correct horse', params);
      final b = await derivePasswordKeys('correct horse', params);

      expect(a.authKey, b.authKey);
      expect(a.authKey, isNot(a.unlockKey));
      expect(a.authKey, hasLength(32));
    });

    test('match the server web page (web/crypto.js)', () async {
      String hex(List<int> b) =>
          b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
      final keys = await derivePasswordKeys('correct horse', params);

      expect(
        hex(keys.authKey),
        'c5a4d55189751a4b887dfaa82644f71949433162a38aaed3d8cdbf481290f0d5',
      );
      expect(
        hex(keys.unlockKey),
        '66afe6662c72e8b0eebae05cb3582e9305b764a1f7aedacd16eb6b9ec628e749',
      );
    });

    test(
      'turn non-ASCII passwords into UTF-8 the same way everywhere',
      () async {
        // * On Android PBKDF2 runs in Java, which must encode the password
        // * exactly like Dart and Node (this vector) do, or sign-in breaks.
        String hex(List<int> b) =>
            b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
        final keys = await derivePasswordKeys(
          'pässwörd 🐦 ñ',
          KdfParams(salt: List.filled(16, 2), iterations: 1000),
        );

        expect(
          hex(keys.authKey),
          '90aff4abd190ace7cc13af576aba4adac634072a3a97d247257471ef18521368',
        );
        expect(
          hex(keys.unlockKey),
          '984919e616b31ba4711f959810b5c7bf934ccc5184e821215262c81dce09a7ec',
        );
      },
    );

    test('wrap the journal key so only the password opens it', () async {
      final right = await derivePasswordKeys('correct horse', params);
      final wrong = await derivePasswordKeys('wrong horse', params);
      final journalKey = randomBytes(32);

      final wrapped = await wrapJournalKey(right.unlockKey, journalKey);

      expect(await unwrapJournalKey(right.unlockKey, wrapped), journalKey);
      await expectLater(
        unwrapJournalKey(wrong.unlockKey, wrapped),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });
  });

  group('records', () {
    test('round-trip and are bound to their id', () async {
      final sealed = await cipher.sealRecord('e1', utf8.encode('{"a":1}'));

      expect(utf8.decode(await cipher.openRecord('e1', sealed)), '{"a":1}');
      expect(sealed, isNot(contains('"a"')));
      await expectLater(
        cipher.openRecord('e2', sealed),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });

    test('media ids hide the hash and depend on the key', () async {
      final other = await JournalCipher.fromJournalKey(List.filled(32, 8));

      expect(cipher.mediaId('abc'), cipher.mediaId('abc'));
      expect(cipher.mediaId('abc'), isNot('abc'));
      expect(cipher.mediaId('abc'), isNot(other.mediaId('abc')));
    });
  });

  group('files', () {
    Future<List<int>> roundTrip(List<int> bytes) async {
      final plain = File('${temp.path}/plain')..writeAsBytesSync(bytes);
      final sealed = File('${temp.path}/sealed');
      final out = File('${temp.path}/out');
      await cipher.encryptFile(plain, sealed);
      await cipher.decryptFile(sealed, out);
      return out.readAsBytesSync();
    }

    final random = Random(3);
    List<int> bytesOf(int n) => List.generate(n, (_) => random.nextInt(256));

    test(
      'round-trip empty, small, exact-chunk and multi-chunk files',
      () async {
        for (final size in [
          0,
          10,
          JournalCipher.chunkSize,
          JournalCipher.chunkSize * 2 + 5,
        ]) {
          final bytes = bytesOf(size);
          expect(await roundTrip(bytes), bytes, reason: 'size $size');
        }
      },
    );

    test('reject a file cut at a chunk boundary', () async {
      final plain = File('${temp.path}/plain')
        ..writeAsBytesSync(bytesOf(JournalCipher.chunkSize * 2 + 5));
      final sealed = File('${temp.path}/sealed');
      await cipher.encryptFile(plain, sealed);
      final bytes = sealed.readAsBytesSync();
      // * Header plus the first two full chunks: looks complete, but the
      // * second chunk isn't marked last.
      const cut = 16 + 2 * (JournalCipher.chunkSize + 16);
      File('${temp.path}/cut').writeAsBytesSync(bytes.sublist(0, cut));

      await expectLater(
        cipher.decryptFile(File('${temp.path}/cut'), File('${temp.path}/o')),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });

    test('reject a changed byte', () async {
      final plain = File('${temp.path}/plain')..writeAsBytesSync(bytesOf(100));
      final sealed = File('${temp.path}/sealed');
      await cipher.encryptFile(plain, sealed);
      final bytes = sealed.readAsBytesSync();
      bytes[40] ^= 1;
      sealed.writeAsBytesSync(bytes);

      await expectLater(
        cipher.decryptFile(sealed, File('${temp.path}/o')),
        throwsA(isA<SecretBoxAuthenticationError>()),
      );
    });
  });

  test('default PBKDF2 cost', () async {
    final watch = Stopwatch()..start();
    await derivePasswordKeys('pw', KdfParams.generate());
    // * Only reported: phones differ. Native crypto makes it faster there.
    // ignore: avoid_print
    print(
      'PBKDF2 ${KdfParams.defaultIterations}: ${watch.elapsedMilliseconds} ms',
    );
  });
}
