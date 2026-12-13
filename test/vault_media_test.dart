import 'dart:io';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/vault/vault_crypto.dart';
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Decrypts like the real cipher, then flips the first byte it wrote.
class _CorruptingCipher implements JournalCipher {
  _CorruptingCipher(this.inner);
  final JournalCipher inner;

  @override
  Future<void> encryptFile(File source, File target) =>
      inner.encryptFile(source, target);

  @override
  Future<void> decryptFile(File source, File target) async {
    await inner.decryptFile(source, target);
    final bytes = await target.readAsBytes();
    bytes[0] ^= 0xff;
    await target.writeAsBytes(bytes);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late JournalCipher cipher;

  File media(Filetype kind, String name) => File(
    p.join(root.path, 'media', switch (kind) {
      Filetype.image => 'images',
      Filetype.video => 'videos',
      Filetype.audio => 'audio',
      Filetype.doc => 'documents',
    }, name),
  )..parent.createSync(recursive: true);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('vault_media_test');
    appData.value = AppData()..directory = root.path;
    FlutterSecureStorage.setMockInitialValues({});
    DecryptedMedia.useAccount('uid-1');
    cipher = await JournalCipher.fromJournalKey(newVaultKey());
  });

  tearDown(() {
    VaultMediaQueue.cancel();
    root.deleteSync(recursive: true);
  });

  test('newEncryptedName is v_ and 32 hex digits', () {
    final name = newEncryptedName();
    expect(name, matches(RegExp(r'^v_[0-9a-f]{32}\.cjm$')));
    expect(newEncryptedName(), isNot(name));
  });

  test(
    'encryptChecked writes a .cjm that decrypts to the same bytes',
    () async {
      final plain = media(Filetype.image, 'photo.jpg')
        ..writeAsBytesSync(List.generate(3 << 20, (i) => i % 251));
      final target = media(Filetype.image, newEncryptedName());
      await encryptChecked(cipher, plain, target);
      expect(target.existsSync(), isTrue);
      expect(plain.existsSync(), isTrue);
      expect(target.readAsBytesSync().take(4), [0x43, 0x4a, 0x4d, 0x31]);
      final back = File('${root.path}/back');
      await cipher.decryptFile(target, back);
      expect(back.readAsBytesSync(), plain.readAsBytesSync());
      // No check copy is left next to it.
      expect(target.parent.listSync().map((f) => p.basename(f.path)).toSet(), {
        'photo.jpg',
        p.basename(target.path),
      });
    },
  );

  test(
    'encryptChecked deletes the target and throws when the check fails',
    () async {
      final plain = media(Filetype.image, 'photo.jpg')
        ..writeAsBytesSync([1, 2, 3, 4]);
      final target = media(Filetype.image, newEncryptedName());
      await expectLater(
        encryptChecked(_CorruptingCipher(cipher), plain, target),
        throwsA(isA<VaultMediaException>()),
      );
      expect(target.existsSync(), isFalse);
      expect(plain.readAsBytesSync(), [1, 2, 3, 4]);
      expect(target.parent.listSync().map((f) => p.basename(f.path)), [
        'photo.jpg',
      ]);
    },
  );

  test('encryptChecked throws for a missing plain file', () async {
    final target = media(Filetype.image, newEncryptedName());
    await expectLater(
      encryptChecked(cipher, media(Filetype.image, 'gone.jpg'), target),
      throwsA(isA<VaultMediaException>()),
    );
    expect(target.existsSync(), isFalse);
  });

  test(
    'wipe deletes tracked files and their thumbnails and empties the list',
    () async {
      final photo = media(Filetype.image, 'photo.jpg')..writeAsBytesSync([1]);
      final thumb = File('${photo.path}_512_resized.jpg')
        ..writeAsBytesSync([2]);
      final old = File('${photo.path}_150_resized.png')..writeAsBytesSync([3]);
      final note = media(Filetype.audio, 'note.m4a')..writeAsBytesSync([4]);
      final other = media(Filetype.image, 'other.jpg')..writeAsBytesSync([5]);
      await DecryptedMedia.track('photo.jpg', Filetype.image);
      await DecryptedMedia.track('note.m4a', Filetype.audio);
      expect(await DecryptedMedia.tracked(), hasLength(2));

      await DecryptedMedia.wipe();

      expect(photo.existsSync(), isFalse);
      expect(thumb.existsSync(), isFalse);
      expect(old.existsSync(), isFalse);
      expect(note.existsSync(), isFalse);
      expect(other.existsSync(), isTrue);
      expect(await DecryptedMedia.tracked(), isEmpty);
    },
  );

  test('wipe keeps files another entry still lists', () async {
    final photo = media(Filetype.image, 'shared.jpg')..writeAsBytesSync([1]);
    await DecryptedMedia.track('shared.jpg', Filetype.image);
    await DecryptedMedia.wipe(keep: {'shared.jpg'});
    expect(photo.existsSync(), isTrue);
    expect(await DecryptedMedia.tracked(), isEmpty);
  });

  test('untrack keeps the file', () async {
    final photo = media(Filetype.image, 'photo.jpg')..writeAsBytesSync([1]);
    await DecryptedMedia.track('photo.jpg', Filetype.image);
    await DecryptedMedia.untrack('photo.jpg');
    await DecryptedMedia.wipe();
    expect(photo.existsSync(), isTrue);
  });

  test('a file tracked but never written does not stop the wipe', () async {
    final note = media(Filetype.audio, 'note.m4a')..writeAsBytesSync([4]);
    await DecryptedMedia.track('never.jpg', Filetype.image);
    await DecryptedMedia.track('note.m4a', Filetype.audio);
    await DecryptedMedia.wipe();
    expect(note.existsSync(), isFalse);
    expect(await DecryptedMedia.tracked(), isEmpty);
  });

  test('each account keeps its own list', () async {
    final photo = media(Filetype.image, 'photo.jpg')..writeAsBytesSync([1]);
    await DecryptedMedia.track('photo.jpg', Filetype.image);
    DecryptedMedia.useAccount('uid-2');
    await DecryptedMedia.wipe();
    expect(photo.existsSync(), isTrue);
    DecryptedMedia.useAccount('uid-1');
    expect(await DecryptedMedia.tracked(), hasLength(1));
  });

  test('sweepOnStart removes copies left by a killed session', () async {
    final photo = media(Filetype.image, 'photo.jpg')..writeAsBytesSync([1]);
    await DecryptedMedia.track('photo.jpg', Filetype.image);
    // A new run of the app: nothing in memory, the list in secure storage.
    DecryptedMedia.useAccount('someone-else');
    await DecryptedMedia.sweepOnStart('uid-1');
    expect(photo.existsSync(), isFalse);
    expect(await DecryptedMedia.tracked(), isEmpty);
  });

  test('queue decrypts images then audio, a video only when ready() asks, '
      'and ready() jumps the queue', () async {
    Future<({String plain, String enc, Filetype kind})> sealed(
      Filetype kind,
      String plain,
    ) async {
      final source = media(kind, '$plain.src')..writeAsStringSync(plain);
      final enc = newEncryptedName();
      await cipher.encryptFile(source, media(kind, enc));
      source.deleteSync();
      return (plain: plain, enc: enc, kind: kind);
    }

    final items = [
      await sealed(Filetype.audio, 'a1.m4a'),
      await sealed(Filetype.video, 'v1.mp4'),
      await sealed(Filetype.image, 'i1.jpg'),
      await sealed(Filetype.image, 'i2.jpg'),
      await sealed(Filetype.audio, 'a2.m4a'),
    ];
    final order = <String>[];
    VaultMediaQueue.onDecrypted = order.add;
    VaultMediaQueue.start(cipher, items);
    expect(VaultMediaQueue.isPending('v1.mp4'), isTrue);
    expect(VaultMediaQueue.isPending('i1.jpg'), isTrue);
    expect(VaultMediaQueue.isPending('unknown.jpg'), isFalse);

    // Asked for while the first image is being decrypted.
    final asked = VaultMediaQueue.ready('a2.m4a');
    await asked;
    expect(media(Filetype.audio, 'a2.m4a').readAsStringSync(), 'a2.m4a');
    await VaultMediaQueue.idle;

    expect(order.first, 'i1.jpg');
    expect(order.indexOf('a2.m4a'), lessThan(order.indexOf('i2.jpg')));
    expect(order.toSet(), {'i1.jpg', 'i2.jpg', 'a1.m4a', 'a2.m4a'});
    expect(order.indexOf('i2.jpg'), lessThan(order.indexOf('a1.m4a')));
    expect(VaultMediaQueue.isPending('v1.mp4'), isTrue);
    expect(media(Filetype.video, 'v1.mp4').existsSync(), isFalse);

    await VaultMediaQueue.ready('v1.mp4');
    expect(media(Filetype.video, 'v1.mp4').readAsStringSync(), 'v1.mp4');
    expect(VaultMediaQueue.isPending('v1.mp4'), isFalse);
    final tracked = (await DecryptedMedia.tracked()).map((t) => t.name);
    expect(tracked.toSet(), {'i1.jpg', 'i2.jpg', 'a1.m4a', 'a2.m4a', 'v1.mp4'});
    VaultMediaQueue.onDecrypted = null;
  });

  test('cancel stops the queue and releases anyone waiting', () async {
    final source = media(Filetype.video, 'src')..writeAsStringSync('x');
    final enc = newEncryptedName();
    await cipher.encryptFile(source, media(Filetype.video, enc));
    VaultMediaQueue.start(cipher, [
      (plain: 'v.mp4', enc: enc, kind: Filetype.video),
    ]);
    final waiting = VaultMediaQueue.ready('v.mp4');
    VaultMediaQueue.cancel();
    await waiting;
    expect(VaultMediaQueue.isPending('v.mp4'), isFalse);
  });
}
