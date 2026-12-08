// Nib the magpie. Licensed under CC BY-NC-SA 4.0, not the GPL: no
// commercial use. See NOTICE.md.

part of '../nib_mascot.dart';

// Nib is drawn in a 512 × 512 space (same coordinates as mascot/src/build.py),
// with an 8-unit margin on every side so raised wings and sparkles fit.

/// Nib's palette — matches mascot/README.md.
abstract final class NibColors {
  static const ink = Color(0xFF1E2010);
  static const plume = Color(0xFF2C301C);
  static const sheen = Color(0xFF4A7268);
  static const paper = Color(0xFFFDFCFB);
  static const cream = Color(0xFFECE2D2);
  static const olive = Color(0xFF434B24);
  static const cheek = Color(0xFFC9877C);
  static const gold = Color(0xFFD9A441);
  static const goldDark = Color(0xFFB5832B);
  static const goldLight = Color(0xFFF2CE7A);
  static const rose = Color(0xFFD9645F);
  static const sky = Color(0xFF9CC9DA);
  static const mouth = Color(0xFF7A3B36);
  static const line = Color(0xFFCDBFA6);
}

enum NibEyes { open, wide, happy, sleep, heart, star }

enum NibCheeks { none, soft, blush }

typedef NibLayer = void Function(Canvas canvas);

/// One drawn moment of Nib. Every animation is a function `t → NibFrame`.
@immutable
class NibFrame {
  const NibFrame({
    this.eyes = NibEyes.open,
    this.rightEyes,
    this.look = Offset.zero,
    this.rightLook,
    this.lid,
    this.blink = 0,
    this.eyeScale = 1,
    this.beakOpen = 0,
    this.beakO = false,
    this.cheeks = NibCheeks.soft,
    this.wingL = 0,
    this.wingR = 0,
    this.wingScaleL = 1,
    this.wingScaleR = 1,
    this.tilt = 0,
    this.shift = Offset.zero,
    this.squash = 1,
    this.tuft = 0,
    this.tail = 0,
    this.feet = true,
    this.shadow = true,
    this.tailVisible = true,
    this.behind = const [],
    this.over = const [],
    this.fx = const [],
    this.foreground = const [],
    this.backdrop = const [],
    this.clip,
  });

  final NibEyes eyes;
  final NibEyes? rightEyes;

  /// Pupil direction, each axis −1…1.
  final Offset look;
  final Offset? rightLook;

  /// Mood eyelid as (outer, inner) y-offsets from the eye centre; covers what's above.
  final (double, double)? lid;

  /// 0 = eyes open, 1 = shut.
  final double blink;
  final double eyeScale;

  /// 0 = closed beak, 1 = fully open.
  final double beakOpen;

  /// Surprised round "o" beak.
  final bool beakO;
  final NibCheeks cheeks;

  /// Wing angles in degrees. Positive raises the wing outward, negative brings it in.
  final double wingL, wingR, wingScaleL, wingScaleR;

  /// Whole-body rotation in degrees around the feet.
  final double tilt;
  final Offset shift;

  /// Vertical squash & stretch around the feet (1 = none).
  final double squash;

  /// Crest and tail sway, in degrees.
  final double tuft, tail;
  final bool feet, shadow, tailVisible;

  /// Extra drawing: behind the body, over the wings (held props), effects
  /// (in stage space, unaffected by hops), and a foreground drawn last.
  final List<NibLayer> behind, over, fx, foreground;

  /// Effects drawn behind the whole bird, in stage space (e.g. confetti).
  final List<NibLayer> backdrop;

  /// Clips the bird (not fx/foreground) — used by the peek animation.
  final Rect? clip;

  NibFrame copyWith({
    double? blink,
    double? squash,
    Offset? shift,
    bool? feet,
    bool? shadow,
    bool? tailVisible,
  }) => NibFrame(
    eyes: eyes,
    rightEyes: rightEyes,
    look: look,
    rightLook: rightLook,
    lid: lid,
    blink: blink ?? this.blink,
    eyeScale: eyeScale,
    beakOpen: beakOpen,
    beakO: beakO,
    cheeks: cheeks,
    wingL: wingL,
    wingR: wingR,
    wingScaleL: wingScaleL,
    wingScaleR: wingScaleR,
    tilt: tilt,
    shift: shift ?? this.shift,
    squash: squash ?? this.squash,
    tuft: tuft,
    tail: tail,
    feet: feet ?? this.feet,
    shadow: shadow ?? this.shadow,
    tailVisible: tailVisible ?? this.tailVisible,
    behind: behind,
    over: over,
    fx: fx,
    foreground: foreground,
    backdrop: backdrop,
    clip: clip,
  );
}

NibLayer _faded(NibLayer layer, double opacity) {
  if (opacity >= .999) return layer;
  return (c) {
    if (opacity <= .001) return;
    c.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, opacity));
    layer(c);
    c.restore();
  };
}

/// Blends two frames: numbers interpolate, props cross-fade, and a change of
/// eye shape (open → hearts, say) is hidden behind a quick blink.
NibFrame _lerpFrame(NibFrame a, NibFrame b, double k) {
  double l(double x, double y) => x + (y - x) * k;
  final late = k >= .5;
  final eyesChange = a.eyes != b.eyes || a.rightEyes != b.rightEyes;
  final swapBlink = 1 - (2 * k - 1).abs(); // 0 → 1 at the halfway swap → 0
  (double, double)? lid;
  if (a.lid != null || b.lid != null) {
    const open = (-37.0, -37.0);
    final la = a.lid ?? open, lb = b.lid ?? open;
    lid = (l(la.$1, lb.$1), l(la.$2, lb.$2));
  }
  List<NibLayer> fade(List<NibLayer> from, List<NibLayer> to) => [
    for (final x in from) _faded(x, 1 - k),
    for (final x in to) _faded(x, k),
  ];
  return NibFrame(
    eyes: late ? b.eyes : a.eyes,
    rightEyes: late ? b.rightEyes : a.rightEyes,
    look: Offset.lerp(a.look, b.look, k)!,
    rightLook: a.rightLook == null && b.rightLook == null
        ? null
        : Offset.lerp(a.rightLook ?? a.look, b.rightLook ?? b.look, k),
    lid: lid,
    blink: eyesChange
        ? math.max(late ? b.blink : a.blink, swapBlink)
        : l(a.blink, b.blink),
    eyeScale: l(a.eyeScale, b.eyeScale),
    beakOpen: a.beakO != b.beakO
        ? (late ? b.beakOpen : a.beakOpen) * (1 - swapBlink)
        : l(a.beakOpen, b.beakOpen),
    beakO: late ? b.beakO : a.beakO,
    cheeks: late ? b.cheeks : a.cheeks,
    wingL: l(a.wingL, b.wingL),
    wingR: l(a.wingR, b.wingR),
    wingScaleL: l(a.wingScaleL, b.wingScaleL),
    wingScaleR: l(a.wingScaleR, b.wingScaleR),
    tilt: l(a.tilt, b.tilt),
    shift: Offset.lerp(a.shift, b.shift, k)!,
    squash: l(a.squash, b.squash),
    tuft: l(a.tuft, b.tuft),
    tail: l(a.tail, b.tail),
    feet: late ? b.feet : a.feet,
    shadow: late ? b.shadow : a.shadow,
    tailVisible: late ? b.tailVisible : a.tailVisible,
    behind: fade(a.behind, b.behind),
    over: fade(a.over, b.over),
    fx: fade(a.fx, b.fx),
    foreground: fade(a.foreground, b.foreground),
    backdrop: fade(a.backdrop, b.backdrop),
    clip: late ? b.clip : a.clip,
  );
}

// ── paint helpers ───────────────────────────────────────────────────────────
const double _sw = 12;

Paint _fill(Color c, [double opacity = 1]) => Paint()
  ..isAntiAlias = true
  ..color = opacity >= 1
      ? c
      : c.withValues(alpha: c.a * opacity.clamp(0.0, 1.0));

Paint _stroke(Color c, double width, [double opacity = 1]) => _fill(c, opacity)
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeJoin = StrokeJoin.round
  ..strokeCap = StrokeCap.round;

void _fillStroke(Canvas c, Path p, Color fill, [double width = _sw]) {
  c.drawPath(p, _fill(fill));
  c.drawPath(p, _stroke(NibColors.ink, width));
}

double _rad(double deg) => deg * math.pi / 180;

void _rotateAbout(Canvas c, double deg, double x, double y) {
  c.translate(x, y);
  c.rotate(_rad(deg));
  c.translate(-x, -y);
}

// ── geometry (ported 1:1 from mascot/src/build.py) ──────────────────────────
final Path _bodyPath = Path()
  ..moveTo(256, 100)
  ..cubicTo(335, 100, 384, 160, 384, 252)
  ..cubicTo(384, 346, 330, 410, 256, 410)
  ..cubicTo(182, 410, 128, 346, 128, 252)
  ..cubicTo(128, 160, 177, 100, 256, 100)
  ..close();
final Path _tuftPath = Path()
  ..moveTo(242, 112)
  ..cubicTo(232, 84, 248, 58, 284, 50)
  ..cubicTo(282, 76, 276, 96, 270, 110)
  ..close();
final Path _wingPath = Path()
  ..moveTo(160, 236)
  ..cubicTo(122, 250, 106, 312, 122, 362)
  ..cubicTo(130, 390, 160, 396, 173, 372)
  ..cubicTo(188, 342, 188, 278, 160, 236)
  ..close();
final Path _scapPath = Path()
  ..moveTo(157, 250)
  ..cubicTo(141, 262, 134, 290, 141, 314)
  ..cubicTo(156, 306, 169, 282, 163, 255)
  ..close();
final Path _tailPath = Path()
  ..moveTo(202, 360)
  ..lineTo(90, 438)
  ..quadraticBezierTo(64, 456, 80, 472)
  ..quadraticBezierTo(95, 484, 114, 468)
  ..lineTo(228, 392)
  ..close();
final Path _headSheen = Path()
  ..moveTo(176, 168)
  ..quadraticBezierTo(196, 128, 236, 118);
final Path _beakClosed = _quadLoop(
  236,
  236,
  [256, 226, 276, 236],
  [268, 256, 256, 266],
  [244, 256, 236, 236],
);
final Path _beakUpper = _quadLoop(
  234,
  234,
  [256, 224, 278, 234],
  [270, 248, 256, 253],
  [242, 248, 234, 234],
);
final Path _beakLower = _quadLoop(
  243,
  258,
  [256, 254, 269, 258],
  [264, 276, 256, 281],
  [248, 276, 243, 258],
);
final Path _beakOUpper = _quadLoop(
  236,
  232,
  [256, 222, 276, 232],
  [268, 244, 256, 248],
  [244, 244, 236, 232],
);
final Path _beakOLower = _quadLoop(
  246,
  268,
  [256, 265, 266, 268],
  [262, 280, 256, 283],
  [250, 280, 246, 268],
);

Path _quadLoop(
  double x,
  double y,
  List<double> a,
  List<double> b,
  List<double> c,
) => Path()
  ..moveTo(x, y)
  ..quadraticBezierTo(a[0], a[1], a[2], a[3])
  ..quadraticBezierTo(b[0], b[1], b[2], b[3])
  ..quadraticBezierTo(c[0], c[1], c[2], c[3])
  ..close();

Path _heart(double cx, double cy, double s) => Path()
  ..moveTo(cx, cy + 8 * s)
  ..cubicTo(cx - 15 * s, cy - 2 * s, cx - 9 * s, cy - 15 * s, cx, cy - 6 * s)
  ..cubicTo(cx + 9 * s, cy - 15 * s, cx + 15 * s, cy - 2 * s, cx, cy + 8 * s)
  ..close();

Path _star(double cx, double cy, double r, {double inner = .48}) {
  final p = Path();
  for (var i = 0; i < 10; i++) {
    final rr = i.isEven ? r : r * inner;
    final a = _rad(-90 + i * 36.0);
    final x = cx + rr * math.cos(a), y = cy + rr * math.sin(a);
    if (i == 0) {
      p.moveTo(x, y);
    } else {
      p.lineTo(x, y);
    }
  }
  return p..close();
}

/// Where a wing tip ends up for a given angle — used to attach props to wings.
Offset _wingTip(bool right, double angle, [double scale = 1]) {
  const px = 160.0, py = 248.0;
  final dx = (140 - px) * scale, dy = (384 - py) * scale;
  final a = _rad(angle);
  final x = px + dx * math.cos(a) - dy * math.sin(a);
  final y = py + dx * math.sin(a) + dy * math.cos(a);
  return right ? Offset(512 - x, y) : Offset(x, y);
}

// ── the painter ─────────────────────────────────────────────────────────────
class _NibPainter extends CustomPainter {
  _NibPainter(this.frame, this.outline, [this.view = fullView]);

  final NibFrame frame;
  final Color? outline;

  /// The part of the 512-unit drawing that fills the widget.
  final Rect view;

  static const Rect fullView = Rect.fromLTWH(-8, -8, 528, 528);
  static const Rect closeUpView = Rect.fromLTWH(86, 28, 340, 340);

  @override
  void paint(Canvas canvas, Size size) {
    final s = math.min(size.width / view.width, size.height / view.height);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    canvas.translate(
      (size.width - view.width * s) / 2,
      (size.height - view.height * s) / 2,
    );
    canvas.scale(s);
    canvas.translate(-view.left, -view.top);
    final o = outline;
    if (o != null) {
      // Sticker outline: the whole drawing, dilated and flooded with `o`.
      const r = 11.0; // dilate works in the (already scaled) canvas space
      canvas.saveLayer(
        null,
        Paint()
          ..imageFilter = ui.ImageFilter.compose(
            outer: ColorFilter.mode(o, BlendMode.srcIn),
            inner: ui.ImageFilter.dilate(radiusX: r, radiusY: r),
          ),
      );
      _scene(canvas, sticker: true);
      canvas.restore();
    }
    _scene(canvas, sticker: false);
    canvas.restore();
  }

  void _scene(Canvas c, {required bool sticker}) {
    final f = frame;
    if (f.shadow && !sticker) {
      final k = (1 + f.shift.dy / 220).clamp(0.55, 1.1);
      c.drawOval(
        Rect.fromCenter(
          center: const Offset(256, 436),
          width: 236 * k,
          height: 26 * k,
        ),
        _fill(NibColors.ink, .10 * k),
      );
    }
    for (final l in f.backdrop) {
      l(c);
    }
    c.save();
    if (f.clip != null) c.clipRect(f.clip!);
    c.translate(f.shift.dx, f.shift.dy);
    if (f.squash != 1) {
      c.translate(256, 420);
      c.scale(1 / math.sqrt(f.squash), f.squash);
      c.translate(-256, -420);
    }
    if (f.tilt != 0) _rotateAbout(c, f.tilt, 256, 420);
    if (f.tailVisible) _tail(c);
    for (final l in f.behind) {
      l(c);
    }
    if (f.feet) _feet(c);
    _tuft(c);
    _body(c);
    _cheeks(c);
    _eye(c, const Offset(212, 206), false, f.eyes, f.look);
    _eye(
      c,
      const Offset(300, 206),
      true,
      f.rightEyes ?? f.eyes,
      f.rightLook ?? f.look,
    );
    _beak(c);
    _wing(c, false, f.wingL, f.wingScaleL);
    _wing(c, true, f.wingR, f.wingScaleR);
    for (final l in f.over) {
      l(c);
    }
    c.restore();
    for (final l in f.fx) {
      l(c);
    }
    for (final l in f.foreground) {
      l(c);
    }
  }

  void _tail(Canvas c) {
    c.save();
    _rotateAbout(c, frame.tail, 215, 376);
    c.drawPath(_tailPath, _fill(NibColors.plume));
    c.drawLine(
      const Offset(186, 388),
      const Offset(100, 450),
      _stroke(NibColors.sheen, 12),
    );
    c.drawPath(_tailPath, _stroke(NibColors.ink, _sw));
    c.restore();
  }

  void _feet(Canvas c) {
    final p = _stroke(NibColors.ink, 9);
    for (final x in const [226.0, 286.0]) {
      const y = 398.0;
      c.drawPath(
        Path()
          ..moveTo(x, y)
          ..lineTo(x, y + 20)
          ..moveTo(x - 14, y + 30)
          ..lineTo(x, y + 20)
          ..lineTo(x + 14, y + 30)
          ..moveTo(x, y + 20)
          ..lineTo(x, y + 32),
        p,
      );
    }
  }

  void _tuft(Canvas c) {
    c.save();
    _rotateAbout(c, frame.tuft, 258, 110);
    _fillStroke(c, _tuftPath, NibColors.plume);
    c.drawLine(
      const Offset(271, 70),
      const Offset(263, 96),
      _stroke(NibColors.cream, 5),
    );
    c.drawCircle(const Offset(262, 100), 3.5, _fill(NibColors.cream));
    c.restore();
  }

  void _body(Canvas c) {
    c.drawPath(_bodyPath, _fill(NibColors.plume));
    c.save();
    c.clipPath(_bodyPath);
    c.drawOval(
      Rect.fromCenter(center: const Offset(256, 356), width: 208, height: 176),
      _fill(NibColors.paper),
    );
    c.restore();
    c.drawPath(_headSheen, _stroke(NibColors.sheen, 9, .9));
    c.drawPath(_bodyPath, _stroke(NibColors.ink, _sw));
  }

  void _cheeks(Canvas c) {
    switch (frame.cheeks) {
      case NibCheeks.none:
        return;
      case NibCheeks.soft:
        for (final x in const [182.0, 330.0]) {
          c.drawOval(
            Rect.fromCenter(center: Offset(x, 250), width: 34, height: 20),
            _fill(NibColors.cheek),
          );
        }
      case NibCheeks.blush:
        for (final x in const [180.0, 332.0]) {
          c.drawOval(
            Rect.fromCenter(center: Offset(x, 252), width: 44, height: 24),
            _fill(NibColors.cheek),
          );
          for (final dx in const [-9.0, 0.0, 9.0]) {
            c.drawLine(
              Offset(x + dx + 3, 245),
              Offset(x + dx - 3, 259),
              _stroke(NibColors.mouth, 3, .6),
            );
          }
        }
    }
  }

  void _eye(Canvas c, Offset ctr, bool right, NibEyes kind, Offset look) {
    final f = frame;
    final cx = ctr.dx, cy = ctr.dy;
    c.save();
    if (f.eyeScale != 1) {
      c.translate(cx, cy);
      c.scale(f.eyeScale);
      c.translate(-cx, -cy);
    }
    final shaped = kind != NibEyes.open && kind != NibEyes.wide;
    if (shaped && f.blink > 0) {
      // squash shut — used when blending between different eye shapes
      c.translate(cx, cy);
      c.scale(1, 1 - .9 * f.blink);
      c.translate(-cx, -cy);
    }
    switch (kind) {
      case NibEyes.open:
      case NibEyes.wide:
        final open = kind == NibEyes.open;
        final rx = open ? 27.0 : 31.0,
            ry = open ? 31.0 : 37.0,
            pr = open ? 19.0 : 11.0;
        final px = cx + look.dx * (rx - pr - 3),
            py = cy + look.dy * (ry - pr - 3);
        final oval = Rect.fromCenter(
          center: ctr,
          width: rx * 2,
          height: ry * 2,
        );
        c.save();
        c.clipPath(Path()..addOval(oval));
        c.drawOval(oval, _fill(NibColors.paper));
        c.drawCircle(Offset(px, py), pr, _fill(NibColors.ink));
        final hs = open ? .32 : .45;
        c.drawCircle(
          Offset(px - pr * hs - 1, py - pr * hs - 2),
          math.max(4.5, pr * .32),
          _fill(NibColors.paper),
        );
        c.drawCircle(
          Offset(px + pr * .4, py + pr * .4),
          2.6,
          _fill(NibColors.paper),
        );
        final lid = f.lid;
        var shut = 0.0; // how closed the lids are, for the closed-eye line
        if (lid != null || f.blink > 0) {
          var outerY = lid?.$1 ?? -ry - 6, innerY = lid?.$2 ?? -ry - 6;
          outerY += (ry + 2 - outerY) * f.blink;
          innerY += (ry + 2 - innerY) * f.blink;
          final ox = right ? cx + rx + 4 : cx - rx - 4,
              ix = right ? cx - rx - 4 : cx + rx + 4;
          c.drawPath(
            Path()
              ..moveTo(ox, cy - ry - 6)
              ..lineTo(ix, cy - ry - 6)
              ..lineTo(ix, cy + innerY)
              ..lineTo(ox, cy + outerY)
              ..close(),
            _fill(NibColors.plume),
          );
          shut = ((math.min(outerY, innerY) - .55 * ry) / (.45 * ry)).clamp(
            0.0,
            1.0,
          );
        }
        c.restore();
        if (shut > 0) {
          c.drawPath(
            Path()
              ..moveTo(cx - 20, cy + 2)
              ..quadraticBezierTo(cx, cy + 14, cx + 20, cy + 2),
            _stroke(NibColors.paper, 7, shut),
          );
        }
      case NibEyes.happy:
        c.drawPath(
          Path()
            ..moveTo(cx - 21, cy + 8)
            ..quadraticBezierTo(cx, cy - 22, cx + 21, cy + 8),
          _stroke(NibColors.paper, 10),
        );
      case NibEyes.sleep:
        c.drawPath(
          Path()
            ..moveTo(cx - 21, cy - 2)
            ..quadraticBezierTo(cx, cy + 18, cx + 21, cy - 2),
          _stroke(NibColors.paper, 9),
        );
      case NibEyes.heart:
        final h = _heart(cx, cy + 2, 2.5);
        c.drawPath(h, _fill(NibColors.rose));
        c.drawPath(h, _stroke(NibColors.paper, 4));
        c.drawCircle(Offset(cx - 12, cy - 10), 5, _fill(NibColors.paper, .9));
      case NibEyes.star:
        final s = _star(cx, cy + 2, 30);
        c.drawPath(s, _fill(NibColors.gold));
        c.drawPath(s, _stroke(NibColors.paper, 4));
    }
    c.restore();
    if (shaped && f.blink > .8) {
      c.drawPath(
        Path()
          ..moveTo(cx - 20, cy + 2)
          ..quadraticBezierTo(cx, cy + 14, cx + 20, cy + 2),
        _stroke(NibColors.paper, 7, (f.blink - .8) / .2),
      );
    }
  }

  void _beak(Canvas c) {
    final f = frame;
    final edge = _stroke(NibColors.ink, 6);
    void part(Path p) {
      c.drawPath(p, _fill(NibColors.cream));
      c.drawPath(p, edge);
    }

    if (f.beakO) {
      final m = Rect.fromCenter(
        center: const Offset(256, 256),
        width: 34,
        height: 38,
      );
      c.drawOval(m, _fill(NibColors.mouth));
      c.drawOval(m, edge);
      part(_beakOUpper);
      part(_beakOLower);
      return;
    }
    final a = f.beakOpen.clamp(0.0, 1.0);
    if (a < .04) {
      part(_beakClosed);
      return;
    }
    final m = Rect.fromCenter(
      center: Offset(256, 246 + 8 * a),
      width: 30,
      height: 8 + 22 * a,
    );
    c.drawOval(m, _fill(NibColors.mouth));
    c.drawOval(m, edge);
    c.save();
    c.translate(0, -(1 - a) * 14);
    part(_beakLower);
    c.restore();
    part(_beakUpper);
  }

  void _wing(Canvas c, bool right, double angle, double scale) {
    c.save();
    if (right) {
      c.translate(512, 0);
      c.scale(-1, 1);
    }
    c.translate(160, 248);
    c.rotate(_rad(angle));
    c.scale(scale);
    c.translate(-160, -248);
    c.drawPath(_wingPath, _fill(NibColors.plume));
    c.save();
    c.clipPath(_wingPath);
    c.drawOval(
      Rect.fromCenter(center: const Offset(142, 388), width: 96, height: 72),
      _fill(NibColors.sheen),
    );
    c.drawPath(_scapPath, _fill(NibColors.paper));
    c.restore();
    c.drawPath(_wingPath, _stroke(NibColors.ink, _sw));
    c.restore();
  }

  @override
  bool shouldRepaint(_NibPainter old) =>
      old.frame != frame || old.outline != outline || old.view != view;
}

// ── props & effects ─────────────────────────────────────────────────────────
void _sparkle(
  Canvas c,
  double cx,
  double cy,
  double s, {
  Color color = NibColors.gold,
  double rot = 0,
}) {
  if (s < .5) return;
  final q = .2 * s;
  final p = Path()
    ..moveTo(cx, cy - s)
    ..quadraticBezierTo(cx + q, cy - q, cx + s, cy)
    ..quadraticBezierTo(cx + q, cy + q, cx, cy + s)
    ..quadraticBezierTo(cx - q, cy + q, cx - s, cy)
    ..quadraticBezierTo(cx - q, cy - q, cx, cy - s)
    ..close();
  c.save();
  _rotateAbout(c, rot, cx, cy);
  c.drawPath(p, _fill(color));
  c.drawPath(p, _stroke(NibColors.ink, math.min(4, s * .3)));
  c.restore();
}

void _notebook(Canvas c, double cx, double cy, {double rot = 0, double s = 1}) {
  c.save();
  c.translate(cx, cy);
  c.rotate(_rad(rot));
  c.scale(s);
  _fillStroke(
    c,
    Path()
      ..moveTo(30, 40)
      ..lineTo(30, 70)
      ..lineTo(40, 61)
      ..lineTo(50, 70)
      ..lineTo(50, 40)
      ..close(),
    NibColors.rose,
    6,
  );
  _fillStroke(
    c,
    Path()
      ..addRRect(RRect.fromLTRBR(-66, -50, 66, 48, const Radius.circular(12))),
    NibColors.cream,
    8,
  );
  _fillStroke(
    c,
    Path()
      ..addRRect(RRect.fromLTRBR(-66, -50, 58, 48, const Radius.circular(12))),
    NibColors.olive,
    8,
  );
  c.drawRRect(
    RRect.fromLTRBR(-30, -26, 30, 0, const Radius.circular(5)),
    _fill(NibColors.cream),
  );
  c.drawPath(_heart(0, -13, .62), _fill(NibColors.rose));
  c.drawLine(
    const Offset(-50, -50),
    const Offset(-50, 48),
    _stroke(NibColors.ink, 5, .45)..strokeCap = StrokeCap.butt,
  );
  c.restore();
}

/// The three handwriting lines on the right-hand page, in open-book coordinates.
final List<Path> _scribbles = [
  for (final y in const [-24.0, -8.0, 8.0]) _makeScribble(y),
];

Path _makeScribble(double y) {
  double sag(double x) {
    final t = (x - 12) / 70;
    return 20 * t * (1 - t);
  }

  final p = Path()..moveTo(16, y - sag(16));
  var x = 16.0;
  var up = true;
  while (x < 78) {
    final nx = math.min(x + 6, 80.0);
    p.quadraticBezierTo(x + 3, y - sag(x + 3) + (up ? -8 : 3), nx, y - sag(nx));
    x = nx;
    up = !up;
  }
  return p;
}

void _openBook(
  Canvas c,
  double cx,
  double cy, {
  List<double> ink = const [1, 1, 1],
  double inkOpacity = 1,
}) {
  c.save();
  c.translate(cx, cy);
  _fillStroke(
    c,
    Path()..addRRect(
      RRect.fromLTRBR(-104, -36, 104, 50, const Radius.circular(12)),
    ),
    NibColors.olive,
    7,
  );
  for (final m in const [-1.0, 1.0]) {
    _fillStroke(
      c,
      Path()
        ..moveTo(0, -38)
        ..cubicTo(30 * m, -50, 72 * m, -48, 96 * m, -38)
        ..lineTo(96 * m, 38)
        ..cubicTo(72 * m, 28, 30 * m, 28, 0, 40)
        ..close(),
      NibColors.paper,
      7,
    );
  }
  final ruled = _stroke(NibColors.line, 4);
  for (final y in const [-20.0, -4.0, 12.0]) {
    for (final m in const [-1.0, 1.0]) {
      c.drawPath(
        Path()
          ..moveTo(82 * m, y)
          ..cubicTo(62 * m, y - 7, 32 * m, y - 7, 12 * m, y),
        ruled,
      );
    }
  }
  // left page: an old entry
  c.drawPath(
    Path()
      ..moveTo(-80, -21)
      ..cubicTo(-70, -30, -64, -14, -54, -24)
      ..cubicTo(-46, -32, -40, -18, -30, -25),
    _stroke(NibColors.olive, 4),
  );
  c.drawPath(_heart(-62, 10, .55), _fill(NibColors.rose));
  // right page: today's entry, written as ink progresses
  final inkPaint = _stroke(NibColors.olive, 4, inkOpacity);
  for (var i = 0; i < _scribbles.length && i < ink.length; i++) {
    final p = ink[i].clamp(0.0, 1.0);
    if (p <= 0) continue;
    final metric = _scribbles[i].computeMetrics().first;
    c.drawPath(metric.extractPath(0, metric.length * p), inkPaint);
  }
  c.drawLine(
    const Offset(0, -38),
    const Offset(0, 40),
    _stroke(NibColors.ink, 5),
  );
  c.restore();
}

void _pen(Canvas c, Offset tip, {double rot = 118, double length = 104}) {
  c.save();
  c.translate(tip.dx, tip.dy);
  c.rotate(_rad(rot));
  _fillStroke(
    c,
    Path()
      ..moveTo(0, 0)
      ..lineTo(-30, -11)
      ..quadraticBezierTo(-36, 0, -30, 11)
      ..close(),
    NibColors.gold,
    6,
  );
  c.drawLine(
    const Offset(-4, 0),
    const Offset(-24, 0),
    _stroke(NibColors.ink, 3),
  );
  _fillStroke(
    c,
    Path()..addRRect(
      RRect.fromLTRBR(-30 - length, -12, -30, 12, const Radius.circular(10)),
    ),
    NibColors.olive,
    6,
  );
  _fillStroke(
    c,
    Path()..addRect(Rect.fromLTWH(-30 - length * .42, -12, 9, 24)),
    NibColors.gold,
    6,
  );
  c.restore();
}

/// A wing-tip "hand" holding a prop.
void _grip(Canvas c, double x, double y, double ang, [double s = 1]) {
  if (s <= .01) return;
  c.save();
  _rotateAbout(c, ang, x, y);
  final oval = Rect.fromCenter(
    center: Offset(x, y),
    width: 52 * s,
    height: 29 * s,
  );
  final p = Path()..addOval(oval);
  c.drawPath(p, _fill(NibColors.plume));
  c.save();
  c.clipPath(p);
  c.drawOval(
    Rect.fromCenter(
      center: Offset(x + 24 * s, y),
      width: 32 * s,
      height: 48 * s,
    ),
    _fill(NibColors.sheen),
  );
  c.restore();
  c.drawPath(p, _stroke(NibColors.ink, 10));
  c.restore();
}

/// A gold "shiny". [spin] is the horizontal scale (cos of the spin angle).
void _coin(Canvas c, double cx, double cy, double r, {double spin = 1}) {
  c.save();
  c.translate(cx, cy);
  c.scale(math.max(spin.abs(), .12), 1);
  c.drawCircle(Offset.zero, r, _fill(NibColors.gold));
  c.drawCircle(Offset.zero, r, _stroke(NibColors.ink, 7));
  c.drawCircle(Offset.zero, r * .62, _stroke(NibColors.goldDark, 5));
  c.drawPath(_star(0, 1, r * .42), _fill(NibColors.goldLight));
  c.drawPath(
    Path()
      ..moveTo(-r * .62, -r * .25)
      ..quadraticBezierTo(-r * .55, -r * .62, -r * .2, -r * .7),
    _stroke(NibColors.paper, 5),
  );
  c.restore();
}

void _bigHeart(Canvas c, double cx, double cy, double s) {
  _fillStroke(c, _heart(cx, cy, s), NibColors.rose, 8);
  c.drawPath(
    Path()
      ..moveTo(cx - 9 * s, cy - 5 * s)
      ..quadraticBezierTo(cx - 8 * s, cy - 10 * s, cx - 3 * s, cy - 9.5 * s),
    _stroke(NibColors.paper, 6, .85),
  );
}

void _letterZ(Canvas c, double x, double y, double size, double opacity) {
  if (opacity <= 0) return;
  c.drawPath(
    Path()
      ..moveTo(x, y)
      ..lineTo(x + size, y)
      ..lineTo(x, y + size)
      ..lineTo(x + size, y + size),
    _stroke(NibColors.olive, size * .24 + 1, opacity),
  );
}

void _drop(Canvas c, double cx, double cy, double s, double opacity) {
  if (opacity <= 0) return;
  final p = Path()
    ..moveTo(cx, cy - 16 * s)
    ..cubicTo(cx + 4 * s, cy - 6 * s, cx + 11 * s, cy, cx + 11 * s, cy + 7 * s)
    ..cubicTo(
      cx + 11 * s,
      cy + 14 * s,
      cx + 5 * s,
      cy + 18 * s,
      cx,
      cy + 18 * s,
    )
    ..cubicTo(
      cx - 5 * s,
      cy + 18 * s,
      cx - 11 * s,
      cy + 14 * s,
      cx - 11 * s,
      cy + 7 * s,
    )
    ..cubicTo(cx - 11 * s, cy, cx - 4 * s, cy - 6 * s, cx, cy - 16 * s)
    ..close();
  c.drawPath(p, _fill(NibColors.sky, opacity));
  c.drawPath(p, _stroke(NibColors.ink, 4, opacity));
}

void _ledge(Canvas c) {
  final r = RRect.fromLTRBR(28, 388, 484, 432, const Radius.circular(14));
  c.drawRRect(r, _fill(NibColors.cream));
  c.drawRRect(r, _stroke(NibColors.ink, _sw));
}

void _question(
  Canvas c,
  double cx,
  double cy,
  double s, {
  double rot = 0,
  double opacity = 1,
}) {
  if (s <= .01 || opacity <= 0) return;
  c.save();
  _rotateAbout(c, rot, cx, cy);
  c.drawPath(
    Path()
      ..moveTo(cx - 14 * s, cy - 14 * s)
      ..cubicTo(
        cx - 14 * s,
        cy - 34 * s,
        cx + 16 * s,
        cy - 34 * s,
        cx + 16 * s,
        cy - 14 * s,
      )
      ..cubicTo(cx + 16 * s, cy - 2 * s, cx, cy - 2 * s, cx, cy + 10 * s),
    _stroke(NibColors.olive, 9 * s, opacity),
  );
  c.drawCircle(Offset(cx, cy + 26 * s), 6 * s, _fill(NibColors.olive, opacity));
  c.restore();
}

void _bang(Canvas c, double cx, double cy, double s, {double rot = 0}) {
  if (s <= .01) return;
  c.save();
  _rotateAbout(c, rot, cx, cy);
  c.drawLine(
    Offset(cx, cy - 22 * s),
    Offset(cx, cy + 6 * s),
    _stroke(NibColors.rose, 10 * s),
  );
  c.drawCircle(Offset(cx, cy + 22 * s), 6 * s, _fill(NibColors.rose));
  c.restore();
}
