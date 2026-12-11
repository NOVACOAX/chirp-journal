// Badge art. Artwork, licensed like Nib under CC BY-NC-SA 4.0,
// not the GPL: no commercial use. See NOTICE.md.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chirp_journal/services/badges.dart';
import 'package:chirp_journal/widgets/badges/trinkets.dart';
import 'package:flutter/animation.dart';
import 'package:flutter/rendering.dart';

/// The glint's full cycle: it crosses in [glintSweep], then rests.
const Duration glintCycle = Duration(milliseconds: 4500);

/// How long the glint takes to cross the trinket.
const Duration glintSweep = Duration(milliseconds: 1350);

/// One sparkle's grow-and-fade cycle.
const Duration twinkleCycle = Duration(milliseconds: 2800);

/// How far behind the previous one each sparkle twinkles.
const Duration twinkleStagger = Duration(milliseconds: 900);

/// A whole number of every motion's period (glint, twinkle, flame waves,
/// and the watch's minute and hour hands): 84 minutes. A repeating
/// controller of this length loops without a jump.
const Duration badgeMotionLoop = Duration(minutes: 84);

/// Bronze has one sparkle, silver two, gold three.
int sparkleCount(BadgeTier tier) => tier.index + 1;

/// Where the glint is at time [t]: 0 entering on the left, 1 gone on the
/// right, or null while it rests.
double? glintProgress(Duration t) {
  final us = t.inMicroseconds % glintCycle.inMicroseconds;
  if (us >= glintSweep.inMicroseconds) return null;
  return Curves.easeInOutSine.transform(us / glintSweep.inMicroseconds);
}

/// How big sparkle [index] is at time [t], from 0.35 to 1. Each grows to
/// full size 45% of the way through its cycle and shrinks back.
double sparkleScale(Duration t, int index) {
  final us =
      (t - twinkleStagger * index).inMicroseconds % twinkleCycle.inMicroseconds;
  final x = us / twinkleCycle.inMicroseconds;
  final f = x < 0.45
      ? Curves.easeInOut.transform(x / 0.45)
      : Curves.easeInOut.transform((1 - x) / 0.55);
  return 0.35 + 0.65 * f;
}

/// The diagonal metal gradient's colours, light to dark.
List<Color> metalColours(BadgeTier tier) => switch (tier) {
  BadgeTier.bronze => const [
    Color(0xFFF0B77A),
    Color(0xFFC47F3E),
    Color(0xFF7A4A1E),
  ],
  BadgeTier.silver => const [
    Color(0xFFFFFFFF),
    Color(0xFFB9C3CF),
    Color(0xFF6D7884),
  ],
  BadgeTier.gold => const [
    Color(0xFFFFF3A8),
    Color(0xFFF2C230),
    Color(0xFFA8760A),
  ],
};

/// The fill of a trinket not earned yet.
const Color unearnedMetal = Color(0xFFDDDDDD);

/// The paper disc under each badge in dark mode, so the dark outline and the
/// greys still read.
const Color badgeDiscColour = Color(0xFFF4EFE6);

/// How opaque the disc is under a badge not earned yet, so earned badges
/// stand out in a grid.
const double unearnedDiscOpacity = 0.4;

/// Where the sparkles sit for each count, in the 96-unit tile: centre x,
/// centre y, size. Listed in the order they twinkle.
const List<List<(double, double, double)>> _sparkles = [
  [(75, 13, 14)],
  [(76, 12, 16), (15.5, 25.5, 11)],
  [(77, 11, 18), (14, 24, 12), (89, 42, 10)],
];

/// A trinket's metal outline scaled to the painter's trinket box, with its
/// bounds.
typedef BadgeMetal = ({Path path, Rect bounds});

/// [trinketPath] scaled for [BadgePainter], built once per kind and shared:
/// don't change the path you get back.
BadgeMetal badgeMetal(BadgeKind kind) => _metals[kind] ??= () {
  final path = trinketPath(
    kind,
  ).transform(BadgePainter._scaleMatrix(BadgePainter._trinketBox.width));
  return (path: path, bounds: path.getBounds());
}();

final Map<BadgeKind, BadgeMetal> _metals = {};

/// Draws one badge: the trinket in its metal, tucked in the nest, with
/// sparkles and the glint. [time] drives the motion; null draws it still
/// (sparkles at full size, no glint).
class BadgePainter extends CustomPainter {
  BadgePainter({
    required this.kind,
    required this.tier,
    this.motion,
    this.phase = Duration.zero,
    this.disc = false,
  }) : super(repaint: motion);

  final BadgeKind kind;
  final BadgeTier? tier;

  /// A repeating 0..1 value over [badgeMotionLoop], or null for still art.
  final Animation<double>? motion;
  final Duration phase;

  /// Whether to sit the badge on a paper disc (dark mode). The art shrinks
  /// to fit inside it.
  final bool disc;

  /// How big the disc is, as a share of the badge's size; its edge is soft.
  static const double _discRadius = 0.48;

  /// How far the art shrinks on the disc: the farthest sparkle tip and nest
  /// twig are about 56 tile units from the centre, so this leaves a margin.
  static const double _onDisc = 0.78;

  // The tile is laid out in 96 units, like the approved mockup.
  static const double _tile = 96;
  static const Rect _trinketBox = Rect.fromLTWH(10, 0, 76, 76);
  static const Rect _nestBox = Rect.fromLTWH(0, 62, 96, 32);

  @override
  void paint(Canvas canvas, Size size) {
    final t = tier;
    final m = motion;
    final time = m == null ? null : phase + badgeMotionLoop * m.value;
    final side = math.min(size.width, size.height);

    if (disc) {
      final centre = size.center(Offset.zero);
      canvas.drawCircle(
        centre,
        side * _discRadius,
        _discPaint(side, t != null),
      );
      canvas.save();
      canvas.translate(centre.dx, centre.dy);
      canvas.scale(_onDisc);
      canvas.translate(-centre.dx, -centre.dy);
    }

    if (t == null) {
      // Not earned: the same drawing in greys at about 35% opacity.
      canvas.saveLayer(
        Offset.zero & size,
        Paint()
          ..color = const Color(0x59000000)
          ..colorFilter = const ColorFilter.matrix(_greyscale),
      );
    }
    canvas.save();
    canvas.scale(side / _tile);
    _paintTrinket(canvas, t, time);
    _paintNest(canvas);
    if (t != null) _paintSparkles(canvas, t, time);
    canvas.restore();
    if (t == null) canvas.restore();
    if (disc) canvas.restore();
  }

  void _paintTrinket(Canvas canvas, BadgeTier? t, Duration? time) {
    const box = _trinketBox;
    canvas.save();
    canvas.translate(box.left, box.top);
    final metal = badgeMetal(kind);
    final path = metal.path;
    final area = Offset.zero & box.size;

    final fill = Paint();
    if (t == null) {
      fill.color = unearnedMetal;
    } else {
      fill.shader = ui.Gradient.linear(
        area.topLeft,
        area.bottomRight,
        metalColours(t),
        const [0, 0.45, 1],
      );
    }
    canvas.drawPath(path, fill);

    final glint = t == null || time == null ? null : glintProgress(time);
    if (glint != null) _paintGlint(canvas, path, metal.bounds, glint);

    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = trinketInk
        ..strokeWidth = box.width * 0.03
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    paintTrinketDetails(canvas, box.size, kind, t, time: time);
    canvas.restore();
  }

  /// A skewed band of white light, clipped to the metal, at [progress]
  /// across it (0 just off its left edge, 1 just off its right).
  void _paintGlint(Canvas canvas, Path metal, Rect b, double progress) {
    const lean = 0.35;
    final band = b.width * 0.45;
    // The band leans, so it needs extra travel to clear the corners.
    final reach = band / 2 + lean * b.height / 2;
    final x = ui.lerpDouble(b.left - reach, b.right + reach, progress)!;
    canvas.save();
    canvas.clipPath(metal);
    canvas.translate(x, b.center.dy);
    canvas.skew(-lean, 0);
    final rect = Rect.fromCenter(
      center: Offset.zero,
      width: band,
      height: b.height + 4,
    );
    canvas.drawRect(
      rect,
      Paint()
        ..shader = ui.Gradient.linear(
          rect.centerLeft,
          rect.centerRight,
          const [Color(0x00FFFFFF), Color(0xD9FFFFFF), Color(0x00FFFFFF)],
          const [0, 0.5, 1],
        ),
    );
    canvas.restore();
  }

  /// The twig nest, the same under every trinket. Drawn in a 120 × 40 box.
  void _paintNest(Canvas canvas) {
    canvas.save();
    canvas.translate(_nestBox.left, _nestBox.top);
    canvas.scale(_nestBox.width / 120);
    Paint twig(int colour, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..color = Color(colour)
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
      Path()
        ..moveTo(6, 10)
        ..quadraticBezierTo(60, 48, 114, 10),
      twig(0xFF7B5A3A, 7),
    );
    canvas.drawPath(
      Path()
        ..moveTo(10, 8)
        ..quadraticBezierTo(60, 40, 110, 6),
      twig(0xFFA07A52, 3),
    );
    canvas.drawPath(
      Path()
        ..moveTo(2, 14)
        ..quadraticBezierTo(40, 38, 84, 30)
        ..moveTo(36, 32)
        ..quadraticBezierTo(80, 40, 118, 12),
      twig(0xFF5E4329, 2.5),
    );
    canvas.drawPath(
      Path()
        ..moveTo(20, 22)
        ..lineTo(8, 30)
        ..moveTo(98, 24)
        ..lineTo(112, 30)
        ..moveTo(60, 30)
        ..lineTo(62, 39),
      twig(0xFF5E4329, 2),
    );
    canvas.restore();
  }

  void _paintSparkles(Canvas canvas, BadgeTier t, Duration? time) {
    final spots = _sparkles[sparkleCount(t) - 1];
    for (var i = 0; i < spots.length; i++) {
      final (cx, cy, d) = spots[i];
      final scale = time == null ? 1.0 : sparkleScale(time, i);
      // Opacity follows the size, from 0.2 small to 1 at full size.
      final opacity = 0.2 + 0.8 * (scale - 0.35) / 0.65;
      canvas.save();
      canvas.translate(cx, cy);
      canvas.scale(d * scale / 20);
      canvas.translate(-10, -10);
      final star = _sparkle();
      canvas.drawPath(
        star,
        Paint()..color = const Color(0xFFFFF8D6).withValues(alpha: opacity),
      );
      canvas.drawPath(
        star,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = trinketInk.withValues(alpha: opacity)
          ..strokeWidth = 1
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.restore();
    }
  }

  /// A 4-point sparkle in a 20 × 20 box.
  static Path _sparkle() => Path()
    ..moveTo(10, 0)
    ..quadraticBezierTo(11, 9, 20, 10)
    ..quadraticBezierTo(11, 11, 10, 20)
    ..quadraticBezierTo(9, 11, 0, 10)
    ..quadraticBezierTo(9, 9, 10, 0)
    ..close();

  static Float64List _scaleMatrix(double k) => Float64List.fromList([
    k, 0, 0, 0, //
    0, k, 0, 0,
    0, 0, 1, 0,
    0, 0, 0, 1,
  ]);

  static const List<double> _greyscale = [
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ];

  Paint? _disc;
  double _discSide = 0;

  /// The disc's soft-edged paint, kept between frames.
  Paint _discPaint(double side, bool earned) {
    final cached = _disc;
    if (cached != null && _discSide == side) return cached;
    _discSide = side;
    return _disc = Paint()
      ..color = earned
          ? badgeDiscColour
          : badgeDiscColour.withValues(alpha: unearnedDiscOpacity)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, side * 0.006);
  }

  @override
  bool shouldRepaint(BadgePainter old) =>
      old.kind != kind ||
      old.tier != tier ||
      old.motion != motion ||
      old.phase != phase ||
      old.disc != disc;
}
