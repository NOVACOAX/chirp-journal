import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:cryptography/cryptography.dart';

/// End-to-end encryption for the self-hosted server. The server stores only
/// what this file produces and can read none of it.
///
/// - The user's password goes through PBKDF2-SHA256 with a per-account salt.
///   HKDF splits the result into an *auth key*, the only thing sent to the
///   server at sign-in, and an *unlock key*, which never leaves the phone.
/// - A random 256-bit *journal key* encrypts everything. The server keeps
///   it wrapped (AES-256-GCM) with the unlock key.
/// - Entries: AES-256-GCM, bound to their entry id.
/// - Media: AES-256-GCM in 1 MiB chunks, so large videos are never held in
///   memory; chunk order and the end of the file are authenticated.
/// - Entry and media ids on the server are HMACs (of the entry id, which is
///   a creation time, and of the content hash), so the server learns neither
///   when entries were written nor whether a file matches known content.

/// Key-derivation settings, stored with the account.
class KdfParams {
  KdfParams({required this.salt, required this.iterations});

  factory KdfParams.generate({int iterations = defaultIterations}) =>
      KdfParams(salt: randomBytes(16), iterations: iterations);

  static const defaultIterations = 310000;

  final List<int> salt;
  final int iterations;
}

/// What a password turns into.
class PasswordKeys {
  PasswordKeys(this.authKey, this.unlockKey);

  /// Sent to the server instead of the password.
  final List<int> authKey;

  /// Unwraps the journal key. Never leaves the phone.
  final List<int> unlockKey;
}

List<int> randomBytes(int length) {
  final random = Random.secure();
  return List<int>.generate(length, (_) => random.nextInt(256));
}

final _gcm = AesGcm.with256bits();

/// RFC 5869's "no salt": HashLen zero bytes. HMAC pads shorter keys with
/// zeros, so this derives exactly what an empty salt does, but Android's
/// native HMAC (used through cryptography_flutter) rejects an empty key.
const _noSalt = <int>[
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, //
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
];

Future<List<int>> _hkdf(List<int> key, String info) async {
  final out = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
    secretKey: SecretKey(key),
    info: utf8.encode('chirp-journal/$info'),
    nonce: _noSalt,
  );
  return out.extractBytes();
}

/// Derives the auth and unlock keys from [password]. Slow on purpose (it
/// runs PBKDF2 [KdfParams.iterations] times).
///
/// Runs in Dart on a background isolate, off the UI thread. (On Android,
/// cryptography_flutter's native PBKDF2 on the main isolate would be much
/// faster; switch once the non-ASCII test vector passes on a phone.)
Future<PasswordKeys> derivePasswordKeys(String password, KdfParams params) {
  final salt = params.salt, iterations = params.iterations;
  Future<PasswordKeys> derive() async {
    final master = await Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: iterations,
      bits: 256,
    ).deriveKeyFromPassword(password: password, nonce: salt);
    final bytes = await master.extractBytes();
    return PasswordKeys(
      await _hkdf(bytes, 'auth'),
      await _hkdf(bytes, 'unlock'),
    );
  }

  return Isolate.run(derive);
}

Future<String> _seal(List<int> key, List<int> plain, List<int> aad) async {
  final box = await _gcm.encrypt(
    plain,
    secretKey: SecretKey(key),
    nonce: _gcm.newNonce(),
    aad: aad,
  );
  return base64.encode(box.concatenation());
}

Future<List<int>> _open(List<int> key, String sealed, List<int> aad) async {
  final box = SecretBox.fromConcatenation(
    base64.decode(sealed),
    nonceLength: _gcm.nonceLength,
    macLength: _gcm.macAlgorithm.macLength,
  );
  return _gcm.decrypt(box, secretKey: SecretKey(key), aad: aad);
}

/// Wraps [journalKey] with [unlockKey] for the server to keep.
Future<String> wrapJournalKey(List<int> unlockKey, List<int> journalKey) =>
    _seal(unlockKey, journalKey, utf8.encode('journal-key'));

/// The journal key from the server's wrapped copy. Throws
/// [SecretBoxAuthenticationError] when [unlockKey] is wrong.
Future<List<int>> unwrapJournalKey(List<int> unlockKey, String wrapped) =>
    _open(unlockKey, wrapped, utf8.encode('journal-key'));

/// Encrypts and decrypts one journal's data with its journal key.
class JournalCipher {
  JournalCipher._(this._recordKey, this._mediaKey, this._idKey);

  static Future<JournalCipher> fromJournalKey(List<int> journalKey) async =>
      JournalCipher._(
        await _hkdf(journalKey, 'records'),
        await _hkdf(journalKey, 'media'),
        await _hkdf(journalKey, 'media-id'),
      );

  final List<int> _recordKey;
  final List<int> _mediaKey;
  final List<int> _idKey;

  static const chunkSize = 1 << 20;
  static const _magic = [0x43, 0x4a, 0x4d, 0x31]; // * "CJM1"
  static const _headerLength = 4 + 4 + 8;
  static const _macLength = 16;

  /// [plain] sealed for the record [id]: base64 of nonce, ciphertext, MAC.
  Future<String> sealRecord(String id, List<int> plain) =>
      _seal(_recordKey, plain, utf8.encode('record:$id'));

  /// Throws [SecretBoxAuthenticationError] if [sealed] was altered or
  /// belongs to another record.
  Future<List<int>> openRecord(String id, String sealed) =>
      _open(_recordKey, sealed, utf8.encode('record:$id'));

  /// Short encrypted text, such as a media file's hash.
  Future<String> sealText(String text) =>
      _seal(_recordKey, utf8.encode(text), utf8.encode('text'));

  Future<String> openText(String sealed) async =>
      utf8.decode(await _open(_recordKey, sealed, utf8.encode('text')));

  /// The server's id for entry [entryId]. Entry ids are creation times, so
  /// they are hidden too.
  String recordId(String entryId) => hashes.Hmac(
    hashes.sha256,
    _idKey,
  ).convert(utf8.encode('record:$entryId')).toString();

  /// The server's id for media with content hash [hash].
  String mediaId(String hash) =>
      hashes.Hmac(hashes.sha256, _idKey).convert(utf8.encode(hash)).toString();

  List<int> _chunkNonce(List<int> prefix, int index) => [
    ...prefix,
    (index >> 24) & 0xff,
    (index >> 16) & 0xff,
    (index >> 8) & 0xff,
    index & 0xff,
  ];

  /// Encrypts [source] into [target], one chunk at a time.
  Future<void> encryptFile(File source, File target) async {
    final input = await source.open();
    final output = target.openWrite();
    try {
      final prefix = randomBytes(8);
      final header = ByteData(_headerLength)
        ..setUint32(4, chunkSize)
        ..buffer.asUint8List().setAll(0, _magic)
        ..buffer.asUint8List().setAll(8, prefix);
      output.add(header.buffer.asUint8List());

      final key = SecretKey(_mediaKey);
      var current = await input.read(chunkSize);
      for (var index = 0; ; index++) {
        final next = current.length == chunkSize
            ? await input.read(chunkSize)
            : Uint8List(0);
        final last = next.isEmpty;
        final box = await _gcm.encrypt(
          current,
          secretKey: key,
          nonce: _chunkNonce(prefix, index),
          aad: [last ? 1 : 0],
        );
        output
          ..add(box.cipherText)
          ..add(box.mac.bytes);
        if (last) break;
        current = next;
      }
    } finally {
      await input.close();
      await output.close();
    }
  }

  /// Decrypts [source] (made by [encryptFile]) into [target]. Throws
  /// [SecretBoxAuthenticationError] or [FormatException] if it was altered,
  /// reordered or cut short.
  Future<void> decryptFile(File source, File target) async {
    final input = await source.open();
    final output = target.openWrite();
    try {
      final header = await input.read(_headerLength);
      if (header.length != _headerLength ||
          !_magic.asMap().entries.every((e) => header[e.key] == e.value)) {
        throw const FormatException('Not an encrypted Chirp Journal file');
      }
      final size = ByteData.sublistView(header).getUint32(4);
      final prefix = header.sublist(8, 16);
      final key = SecretKey(_mediaKey);

      var current = await input.read(size + _macLength);
      for (var index = 0; ; index++) {
        if (current.length < _macLength) {
          throw const FormatException('Encrypted file is cut short');
        }
        final next = current.length == size + _macLength
            ? await input.read(size + _macLength)
            : Uint8List(0);
        final last = next.isEmpty;
        final cut = current.length - _macLength;
        final plain = await _gcm.decrypt(
          SecretBox(
            current.sublist(0, cut),
            nonce: _chunkNonce(prefix, index),
            mac: Mac(current.sublist(cut)),
          ),
          secretKey: key,
          aad: [last ? 1 : 0],
        );
        output.add(plain);
        if (last) break;
        current = next;
      }
    } finally {
      await input.close();
      await output.close();
    }
  }
}
