import 'dart:ui' show PictureRecorder;

import 'package:chirp_journal/services/badges.dart';
import 'package:chirp_journal/widgets/badges/badge_art.dart';
import 'package:chirp_journal/widgets/badges/badge_painter.dart';
import 'package:chirp_journal/widgets/badges/trinkets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(home: Center(child: child));

void main() {
  group('BadgeArt motion', () {
    testWidgets('an earned badge keeps a ticker running', (tester) async {
      await tester.pumpWidget(
        _host(const BadgeArt(kind: BadgeKind.entries, tier: BadgeTier.gold)),
      );
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pump(const Duration(seconds: 5));
      expect(tester.hasRunningAnimations, isTrue);
    });

    testWidgets('an unearned badge has no ticker', (tester) async {
      await tester.pumpWidget(_host(const BadgeArt(kind: BadgeKind.entries)));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('animate: false has no ticker', (tester) async {
      await tester.pumpWidget(
        _host(
          const BadgeArt(
            kind: BadgeKind.entries,
            tier: BadgeTier.gold,
            animate: false,
          ),
        ),
      );
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('Remove animations stops the motion', (tester) async {
      await tester.pumpWidget(
        _host(
          const MediaQuery(
            data: MediaQueryData(disableAnimations: true),
            child: BadgeArt(kind: BadgeKind.entries, tier: BadgeTier.gold),
          ),
        ),
      );
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('an off-screen badge (TickerMode off) has no ticker', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const TickerMode(
            enabled: false,
            child: BadgeArt(kind: BadgeKind.entries, tier: BadgeTier.gold),
          ),
        ),
      );
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('motion starts and stops as the setting changes', (
      tester,
    ) async {
      Widget build(bool disable) => _host(
        MediaQuery(
          data: MediaQueryData(disableAnimations: disable),
          child: const BadgeArt(kind: BadgeKind.moods, tier: BadgeTier.bronze),
        ),
      );
      await tester.pumpWidget(build(true));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(build(false));
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpWidget(build(true));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('BadgeArt painting', () {
    for (final size in [48.0, 80.0, 160.0]) {
      testWidgets('paints every kind and tier at $size dp', (tester) async {
        for (final kind in BadgeKind.values) {
          for (final tier in [...BadgeTier.values, null]) {
            await tester.pumpWidget(
              _host(
                BadgeArt(
                  kind: kind,
                  tier: tier,
                  size: size,
                  phase: const Duration(milliseconds: 700),
                ),
              ),
            );
            await tester.pump(const Duration(milliseconds: 600));
            expect(tester.takeException(), isNull);
            expect(tester.getSize(find.byType(BadgeArt)), Size(size, size));
          }
        }
      });
    }
  });

  group('badge motion timing', () {
    test('sparkle count follows the tier', () {
      expect(sparkleCount(BadgeTier.bronze), 1);
      expect(sparkleCount(BadgeTier.silver), 2);
      expect(sparkleCount(BadgeTier.gold), 3);
    });

    test('the glint crosses in about 1.3 s, then rests', () {
      expect(glintProgress(Duration.zero), 0);
      final mid = glintProgress(const Duration(milliseconds: 675));
      expect(mid, isNotNull);
      expect(mid!, closeTo(0.5, 0.01));
      expect(glintProgress(const Duration(milliseconds: 1400)), isNull);
      expect(glintProgress(const Duration(milliseconds: 4400)), isNull);
      // The next cycle starts again at 4.5 s.
      expect(glintProgress(const Duration(milliseconds: 4500)), 0);
    });

    test('sparkles twinkle in turn on a 2.8 s cycle', () {
      // The first sparkle peaks at 45 % of its cycle.
      expect(
        sparkleScale(const Duration(milliseconds: 1260), 0),
        closeTo(1, 1e-9),
      );
      expect(sparkleScale(Duration.zero, 0), closeTo(0.35, 1e-9));
      // The second starts 0.9 s later, so it peaks 0.9 s later.
      expect(
        sparkleScale(const Duration(milliseconds: 2160), 1),
        closeTo(1, 1e-9),
      );
      expect(
        sparkleScale(const Duration(milliseconds: 1260), 1),
        lessThan(0.9),
      );
      // The cycle repeats.
      expect(
        sparkleScale(const Duration(milliseconds: 1260 + 2800), 0),
        closeTo(1, 1e-9),
      );
      for (var ms = 0; ms < 2800; ms += 50) {
        for (var i = 0; i < 3; i++) {
          final s = sparkleScale(Duration(milliseconds: ms), i);
          expect(s, inInclusiveRange(0.35, 1));
        }
      }
    });
  });

  group('trinkets', () {
    for (final kind in BadgeKind.values) {
      test('${kind.name} has a metal outline inside the unit box', () {
        final b = trinketPath(kind).getBounds();
        expect(b.isEmpty, isFalse);
        expect(b.width, greaterThan(0.3));
        expect(b.height, greaterThan(0.3));
        expect(b.left, greaterThanOrEqualTo(0));
        expect(b.top, greaterThanOrEqualTo(0));
        expect(b.right, lessThanOrEqualTo(1));
        expect(b.bottom, lessThanOrEqualTo(1));
      });
    }

    test('each trinket outline is built once and reused', () {
      for (final kind in BadgeKind.values) {
        expect(identical(trinketPath(kind), trinketPath(kind)), isTrue);
        final a = badgeMetal(kind);
        expect(identical(a, badgeMetal(kind)), isTrue);
        // The painter's copy is the unit outline scaled to its 76-unit box.
        final unit = trinketPath(kind).getBounds();
        expect(a.bounds.left, closeTo(unit.left * 76, 1e-3));
        expect(a.bounds.bottom, closeTo(unit.bottom * 76, 1e-3));
      }
    });

    test('every kind has its own trinket', () {
      // Sample a grid of points: each trinket covers a different set.
      String coverage(BadgeKind kind) {
        final path = trinketPath(kind);
        final buffer = StringBuffer();
        for (var y = 0.025; y < 1; y += 0.05) {
          for (var x = 0.025; x < 1; x += 0.05) {
            buffer.write(path.contains(Offset(x, y)) ? '#' : '.');
          }
        }
        return buffer.toString();
      }

      final shapes = {for (final k in BadgeKind.values) coverage(k)};
      expect(shapes, hasLength(BadgeKind.values.length));
    });

    test('details paint for every kind, tier and unearned', () {
      for (final kind in BadgeKind.values) {
        for (final tier in [...BadgeTier.values, null]) {
          final recorder = PictureRecorder();
          final canvas = Canvas(recorder);
          paintTrinketDetails(canvas, const Size(76, 76), kind, tier);
          recorder.endRecording().dispose();
        }
      }
    });
  });
}
