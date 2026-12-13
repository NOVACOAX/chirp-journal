import 'package:chirp_journal/services/vault/vault_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const fast = 1000;

  test('a new vault key is 32 random bytes', () {
    final a = newVaultKey(), b = newVaultKey();
    expect(a, hasLength(32));
    expect(a, isNot(equals(b)));
  });

  test('PIN round trip', () async {
    final key = newVaultKey();
    final w = await wrapWithPin(key, '482913', iterations: fast);
    expect(w.salt, hasLength(16));
    expect(w.iterations, fast);
    expect(await unwrapWithPin('482913', w.salt, w.iterations, w.wrapped), key);
  });

  test('wrong PIN gives null, not an exception', () async {
    final key = newVaultKey();
    final w = await wrapWithPin(key, '482913', iterations: fast);
    expect(
      await unwrapWithPin('482914', w.salt, w.iterations, w.wrapped),
      isNull,
    );
  });

  test('a damaged wrapped key gives null', () async {
    final w = await wrapWithPin(newVaultKey(), '482913', iterations: fast);
    expect(
      await unwrapWithPin('482913', w.salt, w.iterations, 'not base64!'),
      isNull,
    );
  });

  test('leading zeros matter', () async {
    final key = newVaultKey();
    final w = await wrapWithPin(key, '000123', iterations: fast);
    expect(await unwrapWithPin('000123', w.salt, fast, w.wrapped), key);
    expect(await unwrapWithPin('123000', w.salt, fast, w.wrapped), isNull);
    expect(await unwrapWithPin('0000123', w.salt, fast, w.wrapped), isNull);
    expect(await unwrapWithPin('123', w.salt, fast, w.wrapped), isNull);
  });

  test('isValidPin', () {
    expect(isValidPin('000123'), isTrue);
    expect(isValidPin('12345678901'), isTrue);
    expect(isValidPin('12345'), isFalse);
    expect(isValidPin('12345a'), isFalse);
    expect(isValidPin(' 123456'), isFalse);
    expect(isValidPin('１２３４５６'), isFalse);
    expect(isValidPin('١٢٣٤٥٦'), isFalse);
  });

  test('wrapWithPin refuses an invalid PIN', () {
    expect(
      () => wrapWithPin(newVaultKey(), '12345', iterations: fast),
      throwsArgumentError,
    );
  });

  test('recovery code is 6 groups of 4 Crockford chars', () {
    final pattern = RegExp(
      r'^[0-9A-HJKMNP-TV-Z]{4}(-[0-9A-HJKMNP-TV-Z]{4}){5}$',
    );
    for (var i = 0; i < 50; i++) {
      final code = newRecoveryCode();
      expect(code, matches(pattern));
      expect(parseRecoveryCode(code), hasLength(15));
    }
    expect(newRecoveryCode(), isNot(newRecoveryCode()));
  });

  test('formatRecoveryCode and parseRecoveryCode are inverses', () {
    final bytes = List<int>.generate(15, (i) => i * 17 % 256);
    expect(parseRecoveryCode(formatRecoveryCode(bytes)), bytes);
    expect(
      formatRecoveryCode(List.filled(15, 0)),
      '0000-0000-0000-0000-0000-0000',
    );
    expect(
      formatRecoveryCode(List.filled(15, 255)),
      'ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ-ZZZZ',
    );
  });

  test('parseRecoveryCode forgives case, spaces, O and I', () {
    const code = 'K7QP-2M9X-1111-0000-ABCD-EFGH';
    final bytes = parseRecoveryCode(code)!;
    expect(parseRecoveryCode('k7qp 2m9x iiii oooo abcd efgh'), bytes);
    expect(parseRecoveryCode('K7QP2M9XLLLL0000ABCDEFGH'), bytes);
    expect(parseRecoveryCode(' k7qp-2m9x-1l1i-0o0O-abcd-efgh '), bytes);
  });

  test('parseRecoveryCode refuses wrong lengths and letters', () {
    expect(parseRecoveryCode('K7QP-2M9X-1111-0000-ABCD-EFG'), isNull);
    expect(parseRecoveryCode('K7QP-2M9X-1111-0000-ABCD-EFGHJ'), isNull);
    expect(parseRecoveryCode('K7QP-2M9X-1111-0000-ABCD-EFGU'), isNull);
    expect(parseRecoveryCode(''), isNull);
  });

  test('recovery round trip and wrong code', () async {
    final key = newVaultKey();
    final code = parseRecoveryCode(newRecoveryCode())!;
    final wrapped = await wrapWithRecovery(key, code);
    expect(await unwrapWithRecovery(code, wrapped), key);
    final other = parseRecoveryCode(newRecoveryCode())!;
    expect(await unwrapWithRecovery(other, wrapped), isNull);
  });

  test('a PIN-wrapped key does not open as a recovery-wrapped one', () async {
    final key = newVaultKey();
    final code = parseRecoveryCode(newRecoveryCode())!;
    final w = await wrapWithPin(key, '482913', iterations: fast);
    expect(await unwrapWithRecovery(code, w.wrapped), isNull);
  });
}
