import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const gb = 1000 * 1000 * 1000;

  test('both tiers stay under 1.2 GB', () {
    expect(tierBytes(AiTier.nib), lessThanOrEqualTo(1200000000));
    expect(tierBytes(AiTier.light), lessThan(tierBytes(AiTier.nib)));
  });

  test('nib tier includes every light model', () {
    final light = tierModels(AiTier.light).map((m) => m.id).toSet();
    final nib = tierModels(AiTier.nib).map((m) => m.id).toSet();
    expect(nib.containsAll(light), isTrue);
    expect(nib.difference(light), {'chat'});
  });

  test('without the Cactus engine, Whistle and Mirage are left out', () {
    final ids = tierModels(AiTier.nib, cactusOk: false).map((m) => m.id);
    expect(ids, unorderedEquals(['embed', 'chat']));
  });

  test('every model is pinned and has a hash', () {
    for (final m in aiModels) {
      expect(m.url, contains('/resolve/'));
      expect(m.url, isNot(contains('/resolve/main/')));
      expect(m.sha256, hasLength(64));
      expect(m.bytes, greaterThan(0));
    }
  });

  group('tierSupport', () {
    TierSupport check(AiTier t, {double ram = 8, bool arm = true, int? free}) =>
        tierSupport(
          t,
          ramBytes: (ram * gb).round(),
          arm64: arm,
          freeBytes: free ?? 10 * gb,
        );

    test('nib needs a 6 GB phone', () {
      expect(check(AiTier.nib, ram: 5.0), TierSupport.needsRam);
      expect(check(AiTier.nib, ram: 5.6), TierSupport.ok);
    });

    test('light needs a 4 GB phone', () {
      expect(check(AiTier.light, ram: 3.0), TierSupport.needsRam);
      expect(check(AiTier.light, ram: 3.6), TierSupport.ok);
    });

    test('no arm64 with dot product', () {
      expect(check(AiTier.light, arm: false), TierSupport.needsArm64);
    });

    test('storage short by one byte', () {
      final need = tierBytes(AiTier.nib);
      expect(check(AiTier.nib, free: need - 1), TierSupport.needsStorage);
      expect(check(AiTier.nib, free: need), TierSupport.ok);
    });

    test('bytes already downloaded count towards storage', () {
      final need = tierBytes(AiTier.nib);
      expect(
        tierSupport(
          AiTier.nib,
          ramBytes: 8 * gb,
          arm64: true,
          freeBytes: need - 500,
          downloadedBytes: 500,
        ),
        TierSupport.ok,
      );
    });
  });
}
