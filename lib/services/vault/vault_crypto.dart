import 'dart:convert';

import 'package:cryptography/cryptography.dart';

import '../sync/journal_crypto.dart' show randomBytes;

/// The vault's keys. The vault key (32 random bytes) seals vault entries
/// and media through `JournalCipher.fromJournalKey`. It is kept wrapped
/// twice: with the vault PIN (PBKDF2-SHA256, slow on purpose) and with the
/// recovery code (HKDF, since the code is 120 random bits). Both wraps are
/// AES-256-GCM. Nothing here touches the phone's own PIN or biometrics.

/// PBKDF2 rounds for a new PIN wrap. Timed on the Pixel 8 emulator so one
/// unlock takes about half a second; never below 300000.
const int vaultPinIterations = 600000;

/// 15 bytes = 120 bits = 24 base32 characters.
const int _recoveryBytes = 15;

const _crockford = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

final _gcm = AesGcm.with256bits();

/// RFC 5869's "no salt", as in `journal_crypto.dart`: Android's native HMAC
/// rejects an empty key.
final _noSalt = List<int>.filled(32, 0);

List<int> newVaultKey() => randomBytes(32);

/// Six or more ASCII digits. Kept as a string: leading zeros matter.
bool isValidPin(String pin) => RegExp(r'^[0-9]{6,}$').hasMatch(pin);

Future<List<int>> _pinKey(String pin, List<int> salt, int iterations) async {
  // * Runs on the calling isolate so cryptography_flutter can use the
  // * platform's native PBKDF2. A PIN is ASCII digits, so the non-ASCII
  // * question in derivePasswordKeys doesn't apply.
  final key = await Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: iterations,
    bits: 256,
  ).deriveKeyFromPassword(password: pin, nonce: salt);
  return key.extractBytes();
}

Future<String> _wrap(List<int> key, List<int> plain, String aad) async {
  final box = await _gcm.encrypt(
    plain,
    secretKey: SecretKey(key),
    nonce: _gcm.newNonce(),
    aad: utf8.encode(aad),
  );
  return base64.encode(box.concatenation());
}

/// Null when [key] is wrong or [wrapped] is damaged.
Future<List<int>?> _unwrap(List<int> key, String wrapped, String aad) async {
  try {
    final box = SecretBox.fromConcatenation(
      base64.decode(wrapped),
      nonceLength: _gcm.nonceLength,
      macLength: _gcm.macAlgorithm.macLength,
    );
    return await _gcm.decrypt(
      box,
      secretKey: SecretKey(key),
      aad: utf8.encode(aad),
    );
  } on SecretBoxAuthenticationError {
    return null;
  } on FormatException {
    return null;
  } on ArgumentError {
    // * Includes RangeError: a wrapped key too short to hold a nonce.
    return null;
  }
}

/// [vaultKey] wrapped with [pin]. Throws [ArgumentError] for a PIN that
/// [isValidPin] refuses.
Future<({List<int> salt, int iterations, String wrapped})> wrapWithPin(
  List<int> vaultKey,
  String pin, {
  int iterations = vaultPinIterations,
}) async {
  if (!isValidPin(pin)) throw ArgumentError('Not a vault PIN');
  final salt = randomBytes(16);
  final key = await _pinKey(pin, salt, iterations);
  return (
    salt: salt,
    iterations: iterations,
    wrapped: await _wrap(key, vaultKey, 'vault-key/pin'),
  );
}

/// The vault key, or null when [pin] is wrong.
Future<List<int>?> unwrapWithPin(
  String pin,
  List<int> salt,
  int iterations,
  String wrapped,
) async {
  if (!isValidPin(pin)) return null;
  final key = await _pinKey(pin, salt, iterations);
  return _unwrap(key, wrapped, 'vault-key/pin');
}

/// A new recovery code, `XXXX-XXXX-XXXX-XXXX-XXXX-XXXX`.
String newRecoveryCode() => formatRecoveryCode(randomBytes(_recoveryBytes));

/// [bytes] (15 of them) as six dash-separated groups of four Crockford
/// base32 characters.
String formatRecoveryCode(List<int> bytes) {
  assert(bytes.length == _recoveryBytes);
  var bits = BigInt.zero;
  for (final b in bytes) {
    bits = (bits << 8) | BigInt.from(b & 0xff);
  }
  final chars = List<String>.generate(24, (i) {
    final shift = (23 - i) * 5;
    return _crockford[((bits >> shift) & BigInt.from(31)).toInt()];
  });
  return [
    for (var g = 0; g < 6; g++) chars.sublist(g * 4, g * 4 + 4).join(),
  ].join('-');
}

/// The code's bytes, or null when [typed] isn't 24 valid characters.
/// Forgives case, dashes and spaces, and reads O as 0 and I or L as 1.
List<int>? parseRecoveryCode(String typed) {
  final cleaned = typed
      .toUpperCase()
      .replaceAll(RegExp(r'[\s-]'), '')
      .replaceAll('O', '0')
      .replaceAll(RegExp('[IL]'), '1');
  if (cleaned.length != 24) return null;
  var bits = BigInt.zero;
  for (final c in cleaned.split('')) {
    final v = _crockford.indexOf(c);
    if (v < 0) return null;
    bits = (bits << 5) | BigInt.from(v);
  }
  return List<int>.generate(
    _recoveryBytes,
    (i) =>
        ((bits >> ((_recoveryBytes - 1 - i) * 8)) & BigInt.from(0xff)).toInt(),
  );
}

Future<List<int>> _recoveryKey(List<int> code) async {
  final out = await Hkdf(hmac: Hmac.sha256(), outputLength: 32).deriveKey(
    secretKey: SecretKey(code),
    info: utf8.encode('chirp-journal/vault-recovery'),
    nonce: _noSalt,
  );
  return out.extractBytes();
}

Future<String> wrapWithRecovery(List<int> vaultKey, List<int> code) async =>
    _wrap(await _recoveryKey(code), vaultKey, 'vault-key/recovery');

/// The vault key, or null when [code] is wrong.
Future<List<int>?> unwrapWithRecovery(List<int> code, String wrapped) async =>
    _unwrap(await _recoveryKey(code), wrapped, 'vault-key/recovery');
