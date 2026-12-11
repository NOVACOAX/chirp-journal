import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui show Image, ImageByteFormat;
import 'dart:ui' show PictureRecorder;

import 'package:chirp_journal/services/badges.dart';
import 'package:chirp_journal/widgets/badges/badge_art.dart';
import 'package:chirp_journal/widgets/badges/badge_painter.dart';
import 'package:chirp_journal/widgets/badges/trinkets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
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

    testWidgets('the motion repaints only the badge', (tester) async {
      await tester.pumpWidget(
        _host(const BadgeArt(kind: BadgeKind.entries, tier: BadgeTier.gold)),
      );
      final boundary = find.descendant(
        of: find.byType(BadgeArt),
        matching: find.byType(RepaintBoundary),
      );
      expect(
        find.descendant(of: boundary, matching: find.byType(CustomPaint)),
        findsOneWidget,
      );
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

  group('trinket motion', () {
    double turn(double a) => a % (2 * math.pi);
    double gap(double a, double b) {
      final d = (turn(a) - turn(b)).abs();
      return math.min(d, 2 * math.pi - d);
    }

    test('the minute hand turns once a minute, the hour hand 1/12 as fast', () {
      final rest = watchHands(Duration.zero);
      final later = watchHands(const Duration(seconds: 15));
      expect(gap(later.minute, rest.minute + math.pi / 2), lessThan(1e-9));
      expect(gap(later.hour, rest.hour + math.pi / 24), lessThan(1e-9));
      final minute = watchHands(const Duration(minutes: 1));
      expect(gap(minute.minute, rest.minute), lessThan(1e-9));
      expect(gap(minute.hour, rest.hour + math.pi / 6), lessThan(1e-9));
    });

    test('the hands rest at ten past ten', () {
      final rest = watchHands(Duration.zero);
      // Hour hand towards 10 o'clock, minute hand just past 12.
      expect(turn(rest.hour), closeTo(2 * math.pi * 10 / 12, 0.2));
      expect(turn(rest.minute), closeTo(2 * math.pi * 6 / 60, 0.1));
    });

    test('the hands move smoothly, without ticks', () {
      for (var ms = 0; ms < 3000; ms += 16) {
        final a = watchHands(Duration(milliseconds: ms));
        final b = watchHands(Duration(milliseconds: ms + 16));
        expect(gap(a.minute, b.minute), lessThan(0.01));
        expect(
          gap(b.minute, a.minute + 2 * math.pi * 0.016 / 60),
          lessThan(1e-9),
        );
      }
    });

    test('the flame sways a few degrees and changes height slightly', () {
      var minAngle = 0.0, maxAngle = 0.0, minScale = 2.0, maxScale = 0.0;
      for (var ms = 0; ms < 20000; ms += 10) {
        final f = flameFlicker(Duration(milliseconds: ms));
        minAngle = math.min(minAngle, f.angle);
        maxAngle = math.max(maxAngle, f.angle);
        minScale = math.min(minScale, f.scale);
        maxScale = math.max(maxScale, f.scale);
      }
      // A few degrees each way, never more than about 6.
      expect(maxAngle, inInclusiveRange(0.03, 0.11));
      expect(minAngle, inInclusiveRange(-0.11, -0.03));
      expect(minScale, inInclusiveRange(0.88, 0.98));
      expect(maxScale, inInclusiveRange(1.02, 1.12));
    });

    test('the flame never jumps and is never still for long', () {
      for (var ms = 0; ms < 20000; ms += 16) {
        final a = flameFlicker(Duration(milliseconds: ms));
        final b = flameFlicker(Duration(milliseconds: ms + 16));
        expect((a.angle - b.angle).abs(), lessThan(0.012));
        expect((a.scale - b.scale).abs(), lessThan(0.012));
        // Over a quarter second it always moves a little.
        final c = flameFlicker(Duration(milliseconds: ms + 250));
        expect(
          (a.angle - c.angle).abs() + (a.scale - c.scale).abs(),
          greaterThan(0.002),
        );
      }
    });

    test('nothing jumps when the motion loop repeats', () {
      // Every period divides the loop.
      final loop = badgeMotionLoop.inMicroseconds;
      for (final period in [
        glintCycle,
        twinkleCycle,
        watchMinutePeriod,
        watchMinutePeriod * 12,
        ...flamePeriods,
      ]) {
        expect(loop % period.inMicroseconds, 0, reason: '$period');
      }
      const end = Duration(milliseconds: 1);
      final before = badgeMotionLoop - end;
      final hb = watchHands(before), ha = watchHands(Duration.zero);
      expect(gap(hb.minute, ha.minute), lessThan(0.001));
      expect(gap(hb.hour, ha.hour), lessThan(0.001));
      final fb = flameFlicker(before), fa = flameFlicker(Duration.zero);
      expect((fb.angle - fa.angle).abs(), lessThan(0.002));
      expect((fb.scale - fa.scale).abs(), lessThan(0.002));
      // And the loop really wraps: one loop later is the same as now.
      const t = Duration(seconds: 37);
      expect(
        gap(watchHands(t + badgeMotionLoop).minute, watchHands(t).minute),
        lessThan(1e-6),
      );
      expect(
        flameFlicker(t + badgeMotionLoop).angle,
        closeTo(flameFlicker(t).angle, 1e-9),
      );
    });

    Future<Uint8List> detailsPixels(
      WidgetTester tester,
      BadgeKind kind,
      BadgeTier? tier,
      Duration? time,
    ) async {
      final recorder = PictureRecorder();
      paintTrinketDetails(
        Canvas(recorder),
        const Size(76, 76),
        kind,
        tier,
        time: time,
      );
      final picture = recorder.endRecording();
      final bytes = await tester.runAsync(() async {
        final ui.Image image = await picture.toImage(76, 76);
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return data!.buffer.asUint8List();
      });
      picture.dispose();
      return bytes!;
    }

    for (final kind in [BadgeKind.streak, BadgeKind.weekends]) {
      testWidgets('${kind.name} moves only when earned', (tester) async {
        const t1 = Duration(milliseconds: 300);
        const t2 = Duration(seconds: 7, milliseconds: 450);
        final gold1 = await detailsPixels(tester, kind, BadgeTier.gold, t1);
        final gold2 = await detailsPixels(tester, kind, BadgeTier.gold, t2);
        expect(gold1, isNot(equals(gold2)));
        final grey1 = await detailsPixels(tester, kind, null, t1);
        final grey2 = await detailsPixels(tester, kind, null, t2);
        expect(grey1, equals(grey2));
        // Still art (no time) is the resting pose, which time zero matches.
        final still = await detailsPixels(tester, kind, BadgeTier.gold, null);
        final zero = await detailsPixels(
          tester,
          kind,
          BadgeTier.gold,
          Duration.zero,
        );
        expect(still, equals(zero));
      });

      testWidgets('an unearned ${kind.name} badge paints the same over time', (
        tester,
      ) async {
        final key = GlobalKey();
        await tester.pumpWidget(
          _host(
            RepaintBoundary(
              key: key,
              child: BadgeArt(kind: kind, size: 80),
            ),
          ),
        );
        Future<Uint8List> grab() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final bytes = await tester.runAsync(() async {
            final image = await boundary.toImage();
            final data = await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            );
            image.dispose();
            return data!.buffer.asUint8List();
          });
          return bytes!;
        }

        final first = await grab();
        await tester.pump(const Duration(seconds: 7));
        expect(await grab(), equals(first));
      });
    }
  });

  group('dark mode', () {
    Widget themed(Brightness brightness, BadgeTier? tier) => MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Center(
        child: BadgeArt(kind: BadgeKind.weekends, tier: tier, size: 120),
      ),
    );
    final painted = find.descendant(
      of: find.byType(BadgeArt),
      matching: find.byType(CustomPaint),
    );

    // The colour of the first circle the badge paints, which in dark mode
    // is the disc.
    Color? discColour(WidgetTester tester) {
      Color? found;
      expect(
        painted,
        paints..something((method, args) {
          if (method != #drawCircle) return false;
          found = (args[2] as Paint).color;
          return true;
        }),
      );
      return found;
    }

    testWidgets("an unearned badge's disc is dimmer than an earned one", (
      tester,
    ) async {
      await tester.pumpWidget(themed(Brightness.dark, BadgeTier.bronze));
      final earned = discColour(tester)!;
      await tester.pumpWidget(themed(Brightness.dark, null));
      final unearned = discColour(tester)!;
      expect(earned.a, 1);
      expect(unearned.a, inInclusiveRange(0.3, 0.5));
    });

    for (final tier in [BadgeTier.gold, null]) {
      final label = tier?.name ?? 'unearned';
      testWidgets('a $label badge sits on a paper disc in dark mode', (
        tester,
      ) async {
        await tester.pumpWidget(themed(Brightness.dark, tier));
        expect(painted, paints..circle(x: 60, y: 60, radius: 120 * 0.48));
        expect(
          discColour(tester)!.withValues(alpha: 1).toARGB32(),
          badgeDiscColour.toARGB32(),
        );
      });

      testWidgets('a $label badge has no disc in light mode', (tester) async {
        await tester.pumpWidget(themed(Brightness.light, tier));
        expect(
          painted,
          isNot(paints..circle(x: 60, y: 60, radius: 120 * 0.48)),
        );
      });
    }
  });
}
