// Mood background doodles. Artwork, licensed like Nib under CC BY-NC-SA 4.0,
// not the GPL: no commercial use. See NOTICE.md.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Builds one doodle as a stroked outline inside the unit box (0..1 × 0..1).
typedef DoodleBuilder = Path Function();

/// Things Nib collects. They appear on every mood's background.
const List<DoodleBuilder> collectionDoodles = [
  gem,
  key,
  button,
  feather,
  letter,
  pencil,
  journal,
];

/// What each mood score (1 awful to 5 great) brings, four each.
const Map<int, List<DoodleBuilder>> scoreDoodles = {
  5: [balloon, sun, partyHat, streamer],
  4: [flower, musicNote, butterfly, kite],
  3: [cloud, paperPlane, pottedPlant, pebbles],
  2: [rainCloud, umbrella, puddle, wiltedFlower],
  1: [stormCloud, brokenUmbrella, crumpledPage, snappedPencil],
};

/// One doodle per feeling id (see `feelings` in lib/services/moods.dart).
const Map<String, DoodleBuilder> feelingDoodles = {
  'happy': smiley,
  'excited': firework,
  'proud': crown,
  'loved': heart,
  'grateful': gift,
  'calm': teacup,
  'hopeful': sprout,
  'nostalgic': instantPhoto,
  'tired': sleepyMoon,
  'bored': hourglass,
  'sad': teardrop,
  'lonely': bird,
  'anxious': yarn,
  'stressed': alarmClock,
  'frustrated': knot,
  'angry': kettle,
  'overwhelmed': bigWave,
};

/// Tiny shapes that fill the gaps, like the confetti around Nib.
const List<DoodleBuilder> fillerDoodles = [
  dot,
  dash,
  ring,
  twinkle,
  plus,
  tinyHeart,
];

// ---------------------------------------------------------------------------
// Helpers

Path _circle(Path p, double cx, double cy, double r) =>
    p..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));

Path _line(Path p, double x1, double y1, double x2, double y2) => p
  ..moveTo(x1, y1)
  ..lineTo(x2, y2);

Path _poly(Path p, List<Offset> points, {bool close = false}) {
  p.moveTo(points.first.dx, points.first.dy);
  for (final o in points.skip(1)) {
    p.lineTo(o.dx, o.dy);
  }
  if (close) p.close();
  return p;
}

/// A curve through [count] + 1 samples of [at] for t in 0..1.
Path _curve(Path p, Offset Function(double t) at, {int count = 48}) =>
    _poly(p, [for (var i = 0; i <= count; i++) at(i / count)]);

Path _quad(
  Path p,
  double x1,
  double y1,
  double cx,
  double cy,
  double x2,
  double y2,
) => p
  ..moveTo(x1, y1)
  ..quadraticBezierTo(cx, cy, x2, y2);

/// [path] turned by [angle] radians around ([cx], [cy]).
Path _turn(Path path, double angle, double cx, double cy) {
  final c = math.cos(angle), s = math.sin(angle);
  return path.transform(
    Float64List.fromList([
      c, s, 0, 0, //
      -s, c, 0, 0, //
      0, 0, 1, 0, //
      cx - c * cx + s * cy, cy - s * cx - c * cy, 0, 1,
    ]),
  );
}

/// [path] mirrored left to right: x becomes 1 - x.
Path _mirror(Path path) => path.transform(
  Float64List.fromList([-1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 1, 0, 0, 1]),
);

/// A heart centred at ([cx], [cy]); [s] is its width.
Path _heart(Path p, double cx, double cy, double s) => p
  ..moveTo(cx, cy + 0.35 * s)
  ..cubicTo(cx - 0.5 * s, cy, cx - 0.25 * s, cy - 0.4 * s, cx, cy - 0.15 * s)
  ..cubicTo(cx + 0.25 * s, cy - 0.4 * s, cx + 0.5 * s, cy, cx, cy + 0.35 * s);

/// A small four-point sparkle centred at ([cx], [cy]) with radius [r].
Path _sparkle(Path p, double cx, double cy, double r) => p
  ..moveTo(cx, cy - r)
  ..quadraticBezierTo(cx + r * 0.12, cy - r * 0.12, cx + r, cy)
  ..quadraticBezierTo(cx + r * 0.12, cy + r * 0.12, cx, cy + r)
  ..quadraticBezierTo(cx - r * 0.12, cy + r * 0.12, cx - r, cy)
  ..quadraticBezierTo(cx - r * 0.12, cy - r * 0.12, cx, cy - r)
  ..close();

/// A cloud whose flat base runs along the bottom of [r], with two inner
/// curls.
Path _cloud(Path p, Rect r) {
  Offset at(double x, double y) =>
      Offset(r.left + x * r.width, r.top + y * r.height);
  void quad(Offset c, Offset e) => p.quadraticBezierTo(c.dx, c.dy, e.dx, e.dy);
  void curl(Offset a, Offset c, Offset e) {
    p.moveTo(a.dx, a.dy);
    quad(c, e);
  }

  final start = at(0.08, 1);
  p.moveTo(start.dx, start.dy);
  quad(at(-0.02, 0.6), at(0.2, 0.5));
  quad(at(0.25, 0.05), at(0.55, 0.22));
  quad(at(0.85, 0.05), at(0.85, 0.5));
  quad(at(1.02, 0.6), at(0.92, 1));
  p.close();
  curl(at(0.3, 0.62), at(0.32, 0.42), at(0.5, 0.42));
  curl(at(0.62, 0.72), at(0.66, 0.5), at(0.8, 0.56));
  return p;
}

/// A drop pointing up, [w] wide, from [top] to [bottom].
Path _drop(Path p, double cx, double top, double bottom, double w) {
  final mid = top + (bottom - top) * 0.62;
  return p
    ..moveTo(cx, top)
    ..quadraticBezierTo(
      cx + w / 2,
      mid - (bottom - top) * 0.15,
      cx + w / 2,
      mid,
    )
    ..quadraticBezierTo(cx + w / 2, bottom, cx, bottom)
    ..quadraticBezierTo(cx - w / 2, bottom, cx - w / 2, mid)
    ..quadraticBezierTo(cx - w / 2, mid - (bottom - top) * 0.15, cx, top);
}

/// An umbrella handle from ([x], [top]) down to a hook.
Path _handle(Path p, double x, double top) => p
  ..moveTo(x, top)
  ..lineTo(x, 0.82)
  ..quadraticBezierTo(x, 0.93, x - 0.08, 0.93)
  ..quadraticBezierTo(x - 0.15, 0.93, x - 0.15, 0.85);

// ---------------------------------------------------------------------------
// Nib's collection

Path gem() {
  final p = _poly(Path(), const [
    Offset(0.26, 0.24),
    Offset(0.7, 0.24),
    Offset(0.88, 0.44),
    Offset(0.48, 0.9),
    Offset(0.08, 0.44),
  ], close: true);
  _line(p, 0.08, 0.44, 0.88, 0.44);
  _poly(p, const [Offset(0.34, 0.44), Offset(0.48, 0.9), Offset(0.62, 0.44)]);
  _poly(p, const [
    Offset(0.26, 0.24),
    Offset(0.34, 0.44),
    Offset(0.48, 0.24),
    Offset(0.62, 0.44),
    Offset(0.7, 0.24),
  ]);
  _line(p, 0.2, 0.5, 0.3, 0.6);
  return _sparkle(p, 0.86, 0.12, 0.09);
}

Path key() {
  final p = _circle(Path(), 0.25, 0.5, 0.18);
  _circle(p, 0.25, 0.5, 0.1);
  _circle(p, 0.25, 0.5, 0.025);
  _line(p, 0.43, 0.46, 0.94, 0.46);
  _line(p, 0.43, 0.54, 0.7, 0.54);
  _line(p, 0.48, 0.42, 0.48, 0.58);
  _line(p, 0.53, 0.42, 0.53, 0.58);
  _poly(p, const [
    Offset(0.7, 0.54),
    Offset(0.7, 0.66),
    Offset(0.78, 0.66),
    Offset(0.78, 0.6),
    Offset(0.86, 0.6),
    Offset(0.86, 0.68),
    Offset(0.94, 0.68),
    Offset(0.94, 0.46),
  ]);
  return p;
}

Path button() {
  final p = _circle(Path(), 0.5, 0.5, 0.4);
  _circle(p, 0.5, 0.5, 0.3);
  const holes = [(0.41, 0.41), (0.59, 0.41), (0.41, 0.59), (0.59, 0.59)];
  for (final (x, y) in holes) {
    _circle(p, x, y, 0.045);
  }
  _line(p, 0.44, 0.44, 0.56, 0.56);
  _line(p, 0.56, 0.44, 0.44, 0.56);
  return p
    ..addArc(const Rect.fromLTRB(0.16, 0.16, 0.84, 0.84), math.pi * 1.1, 0.7);
}

Path feather() {
  final p = Path()
    ..moveTo(0.3, 0.76)
    ..cubicTo(0.14, 0.46, 0.44, 0.12, 0.86, 0.08)
    ..cubicTo(0.88, 0.46, 0.6, 0.8, 0.3, 0.76)
    ..close();
  _line(p, 0.12, 0.94, 0.72, 0.26);
  // Barbs on both sides of the shaft.
  for (var i = 0; i < 5; i++) {
    final t = 0.2 + i * 0.15;
    final x = 0.3 + t * 0.42, y = 0.73 - t * 0.47;
    _line(p, x, y, x - 0.1, y - 0.07);
    _line(p, x, y, x + 0.07, y + 0.1);
  }
  return _line(p, 0.24, 0.72, 0.17, 0.66);
}

Path letter() {
  final p = Path()
    ..addRRect(
      RRect.fromLTRBR(0.06, 0.22, 0.94, 0.8, const Radius.circular(0.05)),
    );
  _poly(p, const [Offset(0.08, 0.26), Offset(0.5, 0.56), Offset(0.92, 0.26)]);
  _line(p, 0.08, 0.77, 0.38, 0.52);
  _line(p, 0.92, 0.77, 0.62, 0.52);
  _heart(p, 0.5, 0.6, 0.14);
  return p..addRect(const Rect.fromLTRB(0.72, 0.3, 0.86, 0.46));
}

Path pencil() {
  final p = _poly(Path(), const [
    Offset(0.06, 0.4),
    Offset(0.66, 0.4),
    Offset(0.9, 0.5),
    Offset(0.66, 0.6),
    Offset(0.06, 0.6),
  ], close: true);
  _line(p, 0.66, 0.4, 0.66, 0.6);
  _line(p, 0.18, 0.4, 0.18, 0.6);
  _line(p, 0.22, 0.4, 0.22, 0.6);
  _line(p, 0.26, 0.5, 0.6, 0.5);
  _line(p, 0.83, 0.47, 0.83, 0.53);
  return _turn(p, -math.pi / 5, 0.5, 0.5);
}

Path journal() {
  final p = Path()
    ..addRRect(
      RRect.fromLTRBR(0.2, 0.08, 0.76, 0.88, const Radius.circular(0.05)),
    );
  _line(p, 0.3, 0.08, 0.3, 0.88);
  _line(p, 0.67, 0.08, 0.67, 0.88);
  _line(p, 0.76, 0.12, 0.8, 0.14);
  _line(p, 0.8, 0.14, 0.8, 0.86);
  _line(p, 0.8, 0.86, 0.76, 0.88);
  p.addRect(const Rect.fromLTRB(0.38, 0.24, 0.6, 0.4));
  _line(p, 0.42, 0.3, 0.56, 0.3);
  _line(p, 0.42, 0.34, 0.52, 0.34);
  return _poly(p, const [
    Offset(0.5, 0.88),
    Offset(0.5, 0.97),
    Offset(0.53, 0.94),
    Offset(0.56, 0.97),
    Offset(0.56, 0.88),
  ]);
}

// ---------------------------------------------------------------------------
// 5: great

Path balloon() {
  final p = Path()..addOval(const Rect.fromLTRB(0.24, 0.04, 0.76, 0.62));
  _quad(p, 0.5, 0.04, 0.36, 0.33, 0.5, 0.62);
  _quad(p, 0.5, 0.04, 0.64, 0.33, 0.5, 0.62);
  _quad(p, 0.33, 0.2, 0.36, 0.12, 0.43, 0.1);
  _poly(p, const [
    Offset(0.5, 0.62),
    Offset(0.44, 0.69),
    Offset(0.56, 0.69),
  ], close: true);
  return p
    ..moveTo(0.5, 0.69)
    ..cubicTo(0.38, 0.76, 0.62, 0.84, 0.5, 0.88)
    ..quadraticBezierTo(0.42, 0.92, 0.5, 0.97);
}

Path sun() {
  final p = _circle(Path(), 0.5, 0.5, 0.22);
  for (var i = 0; i < 12; i++) {
    final a = i * math.pi / 6;
    final r = i.isEven ? 0.45 : 0.37;
    _line(
      p,
      0.5 + 0.29 * math.cos(a),
      0.5 + 0.29 * math.sin(a),
      0.5 + r * math.cos(a),
      0.5 + r * math.sin(a),
    );
  }
  _circle(p, 0.43, 0.46, 0.02);
  _circle(p, 0.57, 0.46, 0.02);
  return _quad(p, 0.42, 0.56, 0.5, 0.63, 0.58, 0.56);
}

Path partyHat() {
  final p = _poly(Path(), const [
    Offset(0.5, 0.14),
    Offset(0.8, 0.84),
    Offset(0.2, 0.84),
  ], close: true);
  // Pom-pom.
  for (var i = 0; i < 6; i++) {
    final a = i * math.pi / 3;
    _line(p, 0.5, 0.1, 0.5 + 0.07 * math.cos(a), 0.1 + 0.07 * math.sin(a));
  }
  _quad(p, 0.37, 0.44, 0.5, 0.48, 0.61, 0.38);
  _quad(p, 0.29, 0.64, 0.5, 0.7, 0.7, 0.6);
  for (final (x, y) in const [
    (0.46, 0.34),
    (0.42, 0.56),
    (0.58, 0.54),
    (0.5, 0.76),
  ]) {
    _circle(p, x, y, 0.022);
  }
  return _quad(p, 0.2, 0.84, 0.5, 0.98, 0.8, 0.84);
}

Path streamer() {
  final p = _curve(Path(), (t) {
    final a = t * 2 * math.pi * 3;
    return Offset(
      0.12 + 0.62 * t + 0.09 * math.sin(a),
      0.2 + 0.5 * t + 0.12 * math.cos(a) - 0.06,
    );
  }, count: 120);
  _line(p, 0.72, 0.16, 0.8, 0.22);
  _line(p, 0.86, 0.36, 0.9, 0.46);
  _circle(p, 0.86, 0.84, 0.03);
  _circle(p, 0.2, 0.72, 0.025);
  return _sparkle(p, 0.62, 0.1, 0.07);
}

// ---------------------------------------------------------------------------
// 4: good

Path flower() {
  final p = Path();
  for (var i = 0; i < 6; i++) {
    final a = -math.pi / 2 + i * math.pi / 3;
    final petal = Path()
      ..moveTo(0.5, 0.36)
      ..quadraticBezierTo(0.66, 0.31, 0.74, 0.36)
      ..quadraticBezierTo(0.66, 0.41, 0.5, 0.36)
      ..moveTo(0.58, 0.36)
      ..lineTo(0.68, 0.36);
    p.addPath(_turn(petal, a, 0.5, 0.36), Offset.zero);
  }
  _circle(p, 0.5, 0.36, 0.06);
  _circle(p, 0.5, 0.36, 0.02);
  _line(p, 0.5, 0.62, 0.5, 0.96);
  p
    ..moveTo(0.5, 0.82)
    ..quadraticBezierTo(0.7, 0.86, 0.74, 0.7)
    ..quadraticBezierTo(0.56, 0.68, 0.5, 0.82)
    ..moveTo(0.5, 0.74)
    ..quadraticBezierTo(0.3, 0.76, 0.26, 0.62)
    ..quadraticBezierTo(0.44, 0.6, 0.5, 0.74);
  _line(p, 0.52, 0.8, 0.66, 0.74);
  return _line(p, 0.48, 0.72, 0.34, 0.66);
}

Path musicNote() {
  final p = Path()
    ..addOval(const Rect.fromLTRB(0.12, 0.66, 0.38, 0.86))
    ..addOval(const Rect.fromLTRB(0.56, 0.58, 0.82, 0.78));
  _line(p, 0.38, 0.76, 0.38, 0.2);
  _line(p, 0.82, 0.68, 0.82, 0.12);
  _line(p, 0.38, 0.2, 0.82, 0.12);
  _line(p, 0.38, 0.3, 0.82, 0.22);
  _quad(p, 0.12, 0.36, 0.06, 0.44, 0.12, 0.52);
  return _quad(p, 0.92, 0.3, 0.98, 0.38, 0.92, 0.46);
}

Path butterfly() {
  final p = Path()
    ..moveTo(0.48, 0.4)
    ..cubicTo(0.3, 0.05, 0.02, 0.12, 0.14, 0.4)
    ..quadraticBezierTo(0.22, 0.52, 0.48, 0.48)
    ..moveTo(0.48, 0.52)
    ..cubicTo(0.2, 0.55, 0.18, 0.88, 0.42, 0.78)
    ..quadraticBezierTo(0.5, 0.7, 0.48, 0.56);
  _circle(p, 0.28, 0.3, 0.06);
  _circle(p, 0.36, 0.66, 0.04);
  _circle(p, 0.2, 0.36, 0.018);
  p.addPath(_mirror(p), Offset.zero);
  p.addOval(const Rect.fromLTRB(0.47, 0.3, 0.53, 0.82));
  _quad(p, 0.49, 0.3, 0.44, 0.18, 0.38, 0.12);
  _quad(p, 0.51, 0.3, 0.56, 0.18, 0.62, 0.12);
  _circle(p, 0.37, 0.11, 0.018);
  return _circle(p, 0.63, 0.11, 0.018);
}

Path kite() {
  final p = _poly(Path(), const [
    Offset(0.42, 0.04),
    Offset(0.72, 0.32),
    Offset(0.42, 0.66),
    Offset(0.12, 0.32),
  ], close: true);
  _line(p, 0.42, 0.04, 0.42, 0.66);
  _line(p, 0.12, 0.32, 0.72, 0.32);
  _poly(p, const [
    Offset(0.42, 0.16),
    Offset(0.6, 0.32),
    Offset(0.42, 0.52),
    Offset(0.24, 0.32),
  ], close: true);
  p
    ..moveTo(0.42, 0.66)
    ..cubicTo(0.58, 0.78, 0.7, 0.7, 0.92, 0.94);
  // Bows on the tail.
  for (final (x, y) in const [(0.6, 0.74), (0.8, 0.8)]) {
    _poly(p, [
      Offset(x - 0.05, y - 0.04),
      Offset(x + 0.05, y + 0.04),
      Offset(x + 0.05, y - 0.04),
      Offset(x - 0.05, y + 0.04),
    ], close: true);
  }
  return p;
}

// ---------------------------------------------------------------------------
// 3: okay

Path cloud() {
  final p = _cloud(Path(), const Rect.fromLTRB(0.05, 0.25, 0.95, 0.72));
  _line(p, 0.2, 0.84, 0.5, 0.84);
  return _line(p, 0.58, 0.84, 0.72, 0.84);
}

Path paperPlane() {
  final p = _poly(Path(), const [
    Offset(0.2, 0.42),
    Offset(0.94, 0.1),
    Offset(0.66, 0.74),
  ], close: true);
  _poly(p, const [
    Offset(0.94, 0.1),
    Offset(0.5, 0.54),
    Offset(0.5, 0.72),
    Offset(0.59, 0.6),
  ]);
  _line(p, 0.42, 0.42, 0.66, 0.3);
  // Dashed trail.
  _line(p, 0.4, 0.7, 0.32, 0.76);
  _line(p, 0.26, 0.8, 0.18, 0.84);
  return _line(p, 0.12, 0.86, 0.05, 0.88);
}

Path pottedPlant() {
  final p = _poly(Path(), const [
    Offset(0.28, 0.66),
    Offset(0.72, 0.66),
    Offset(0.66, 0.95),
    Offset(0.34, 0.95),
  ], close: true);
  p.addRect(const Rect.fromLTRB(0.24, 0.58, 0.76, 0.66));
  _line(p, 0.36, 0.8, 0.64, 0.8);
  _line(p, 0.5, 0.58, 0.5, 0.28);
  p
    ..moveTo(0.5, 0.48)
    ..quadraticBezierTo(0.16, 0.48, 0.18, 0.22)
    ..quadraticBezierTo(0.44, 0.22, 0.5, 0.48)
    ..moveTo(0.5, 0.38)
    ..quadraticBezierTo(0.56, 0.1, 0.84, 0.1)
    ..quadraticBezierTo(0.84, 0.38, 0.5, 0.38);
  _line(p, 0.47, 0.45, 0.26, 0.28);
  return _line(p, 0.53, 0.36, 0.76, 0.16);
}

Path pebbles() {
  final p = Path()
    ..addOval(const Rect.fromLTRB(0.04, 0.56, 0.5, 0.88))
    ..addOval(const Rect.fromLTRB(0.5, 0.6, 0.96, 0.9))
    ..addOval(const Rect.fromLTRB(0.26, 0.24, 0.68, 0.56));
  _quad(p, 0.12, 0.7, 0.26, 0.62, 0.4, 0.68);
  _quad(p, 0.34, 0.38, 0.46, 0.32, 0.6, 0.38);
  _circle(p, 0.7, 0.72, 0.02);
  _circle(p, 0.8, 0.78, 0.02);
  return _circle(p, 0.76, 0.68, 0.015);
}

// ---------------------------------------------------------------------------
// 2: bad

Path rainCloud() {
  final p = _cloud(Path(), const Rect.fromLTRB(0.05, 0.06, 0.95, 0.5));
  _drop(p, 0.28, 0.6, 0.74, 0.07);
  _drop(p, 0.5, 0.64, 0.78, 0.07);
  _drop(p, 0.72, 0.6, 0.74, 0.07);
  _drop(p, 0.39, 0.8, 0.94, 0.07);
  return _drop(p, 0.61, 0.8, 0.94, 0.07);
}

Path umbrella() {
  final p = Path()
    ..moveTo(0.08, 0.5)
    ..arcToPoint(const Offset(0.92, 0.5), radius: const Radius.circular(0.42))
    ..quadraticBezierTo(0.78, 0.4, 0.64, 0.5)
    ..quadraticBezierTo(0.5, 0.4, 0.36, 0.5)
    ..quadraticBezierTo(0.22, 0.4, 0.08, 0.5)
    ..close();
  _quad(p, 0.5, 0.08, 0.3, 0.2, 0.36, 0.5);
  _quad(p, 0.5, 0.08, 0.7, 0.2, 0.64, 0.5);
  _line(p, 0.5, 0.08, 0.5, 0.02);
  _handle(p, 0.5, 0.46);
  _drop(p, 0.08, 0.6, 0.72, 0.06);
  return _drop(p, 0.92, 0.64, 0.76, 0.06);
}

Path puddle() {
  final p = Path()
    ..moveTo(0.12, 0.74)
    ..cubicTo(0.06, 0.58, 0.4, 0.58, 0.5, 0.63)
    ..cubicTo(0.62, 0.55, 0.96, 0.58, 0.9, 0.74)
    ..cubicTo(0.94, 0.9, 0.55, 0.92, 0.45, 0.87)
    ..cubicTo(0.28, 0.94, 0.06, 0.9, 0.12, 0.74)
    ..close()
    ..addOval(const Rect.fromLTRB(0.32, 0.68, 0.68, 0.8));
  _drop(p, 0.5, 0.06, 0.36, 0.14);
  _line(p, 0.3, 0.6, 0.24, 0.5);
  return _line(p, 0.7, 0.6, 0.76, 0.5);
}

Path wiltedFlower() {
  final p = Path()
    ..moveTo(0.3, 0.96)
    ..cubicTo(0.24, 0.5, 0.42, 0.14, 0.7, 0.22)
    ..moveTo(0.3, 0.74)
    ..quadraticBezierTo(0.1, 0.72, 0.06, 0.88)
    ..quadraticBezierTo(0.24, 0.9, 0.3, 0.74);
  _line(p, 0.28, 0.76, 0.14, 0.84);
  // Head hanging down: a bell with a ragged edge.
  p
    ..moveTo(0.62, 0.28)
    ..cubicTo(0.56, 0.38, 0.56, 0.5, 0.58, 0.58)
    ..lineTo(0.63, 0.53)
    ..lineTo(0.68, 0.6)
    ..lineTo(0.73, 0.53)
    ..lineTo(0.78, 0.58)
    ..cubicTo(0.82, 0.48, 0.82, 0.36, 0.76, 0.28)
    ..quadraticBezierTo(0.69, 0.22, 0.62, 0.28);
  _line(p, 0.68, 0.32, 0.68, 0.52);
  // A fallen petal.
  return p..addOval(const Rect.fromLTRB(0.74, 0.84, 0.9, 0.92));
}

// ---------------------------------------------------------------------------
// 1: awful

Path stormCloud() {
  final p = _cloud(Path(), const Rect.fromLTRB(0.05, 0.04, 0.95, 0.5));
  _poly(p, const [
    Offset(0.54, 0.56),
    Offset(0.4, 0.76),
    Offset(0.52, 0.76),
    Offset(0.44, 0.96),
    Offset(0.64, 0.7),
    Offset(0.52, 0.7),
    Offset(0.62, 0.56),
  ], close: true);
  _line(p, 0.24, 0.6, 0.18, 0.74);
  _line(p, 0.3, 0.72, 0.25, 0.84);
  _line(p, 0.78, 0.6, 0.72, 0.74);
  return _line(p, 0.86, 0.66, 0.81, 0.78);
}

Path brokenUmbrella() {
  final p = Path()
    ..moveTo(0.12, 0.1)
    ..quadraticBezierTo(0.5, 0.6, 0.88, 0.1)
    ..quadraticBezierTo(0.75, 0.18, 0.62, 0.1)
    ..quadraticBezierTo(0.5, 0.18, 0.38, 0.1)
    ..quadraticBezierTo(0.25, 0.18, 0.12, 0.1);
  _line(p, 0.5, 0.35, 0.38, 0.12);
  _line(p, 0.5, 0.35, 0.62, 0.12);
  _line(p, 0.5, 0.35, 0.22, 0.16);
  _handle(p, 0.5, 0.35);
  // Gusts.
  p
    ..moveTo(0.02, 0.5)
    ..lineTo(0.22, 0.5)
    ..quadraticBezierTo(0.3, 0.5, 0.28, 0.44)
    ..moveTo(0.7, 0.64)
    ..lineTo(0.9, 0.64)
    ..quadraticBezierTo(0.98, 0.64, 0.96, 0.58);
  return _line(p, 0.62, 0.74, 0.84, 0.74);
}

Path crumpledPage() {
  final p = _poly(Path(), const [
    Offset(0.14, 0.2),
    Offset(0.44, 0.08),
    Offset(0.84, 0.16),
    Offset(0.92, 0.5),
    Offset(0.82, 0.9),
    Offset(0.4, 0.94),
    Offset(0.1, 0.8),
    Offset(0.2, 0.5),
  ], close: true);
  _poly(p, const [Offset(0.44, 0.08), Offset(0.5, 0.44), Offset(0.92, 0.5)]);
  _poly(p, const [Offset(0.2, 0.5), Offset(0.5, 0.44), Offset(0.4, 0.94)]);
  _line(p, 0.5, 0.44, 0.82, 0.9);
  _line(p, 0.14, 0.2, 0.32, 0.3);
  // Scribbled writing.
  _poly(p, const [
    Offset(0.56, 0.24),
    Offset(0.62, 0.2),
    Offset(0.68, 0.26),
    Offset(0.74, 0.22),
  ]);
  _poly(p, const [Offset(0.58, 0.32), Offset(0.66, 0.3), Offset(0.76, 0.34)]);
  return _poly(p, const [
    Offset(0.24, 0.62),
    Offset(0.3, 0.58),
    Offset(0.36, 0.64),
  ]);
}

Path snappedPencil() {
  final eraserHalf = _poly(Path(), const [
    Offset(0.04, 0.38),
    Offset(0.46, 0.38),
    Offset(0.41, 0.45),
    Offset(0.48, 0.5),
    Offset(0.42, 0.56),
    Offset(0.47, 0.62),
    Offset(0.04, 0.62),
  ], close: true);
  _line(eraserHalf, 0.14, 0.38, 0.14, 0.62);
  _line(eraserHalf, 0.18, 0.38, 0.18, 0.62);
  _line(eraserHalf, 0.24, 0.5, 0.38, 0.5);
  final tipHalf = _poly(Path(), const [
    Offset(0.56, 0.38),
    Offset(0.72, 0.38),
    Offset(0.96, 0.5),
    Offset(0.72, 0.62),
    Offset(0.55, 0.62),
    Offset(0.6, 0.56),
    Offset(0.53, 0.5),
    Offset(0.59, 0.44),
  ], close: true);
  _line(tipHalf, 0.72, 0.38, 0.72, 0.62);
  _line(tipHalf, 0.88, 0.46, 0.88, 0.54);
  final p = Path()
    ..addPath(_turn(eraserHalf, 0.4, 0.3, 0.5), Offset.zero)
    ..addPath(_turn(tipHalf, -0.4, 0.74, 0.5), Offset.zero);
  // Splinters.
  _line(p, 0.5, 0.24, 0.52, 0.16);
  _line(p, 0.44, 0.22, 0.4, 0.14);
  return _line(p, 0.56, 0.26, 0.62, 0.2);
}

// ---------------------------------------------------------------------------
// Feelings

Path smiley() {
  final p = _circle(Path(), 0.5, 0.5, 0.4);
  _circle(p, 0.37, 0.42, 0.035);
  _circle(p, 0.63, 0.42, 0.035);
  _quad(p, 0.33, 0.6, 0.5, 0.76, 0.67, 0.6);
  _line(p, 0.22, 0.56, 0.26, 0.52);
  _line(p, 0.26, 0.58, 0.3, 0.54);
  _line(p, 0.7, 0.52, 0.74, 0.56);
  _line(p, 0.74, 0.54, 0.78, 0.58);
  return p
    ..addArc(const Rect.fromLTRB(0.18, 0.18, 0.82, 0.82), math.pi * 1.15, 0.6);
}

Path firework() {
  final p = Path();
  for (var i = 0; i < 10; i++) {
    final a = i * math.pi / 5;
    _line(
      p,
      0.5 + 0.09 * math.cos(a),
      0.4 + 0.09 * math.sin(a),
      0.5 + 0.24 * math.cos(a),
      0.4 + 0.24 * math.sin(a),
    );
    _circle(p, 0.5 + 0.32 * math.cos(a), 0.4 + 0.32 * math.sin(a), 0.022);
  }
  _sparkle(p, 0.86, 0.84, 0.08);
  _sparkle(p, 0.14, 0.86, 0.06);
  _line(p, 0.5, 0.8, 0.5, 0.86);
  return _line(p, 0.5, 0.91, 0.5, 0.96);
}

Path crown() {
  final p = _poly(Path(), const [
    Offset(0.14, 0.8),
    Offset(0.1, 0.32),
    Offset(0.32, 0.52),
    Offset(0.5, 0.22),
    Offset(0.68, 0.52),
    Offset(0.9, 0.32),
    Offset(0.86, 0.8),
  ], close: true);
  _line(p, 0.13, 0.68, 0.87, 0.68);
  _circle(p, 0.1, 0.26, 0.04);
  _circle(p, 0.5, 0.16, 0.04);
  _circle(p, 0.9, 0.26, 0.04);
  _circle(p, 0.5, 0.74, 0.035);
  _circle(p, 0.3, 0.74, 0.025);
  return _circle(p, 0.7, 0.74, 0.025);
}

Path heart() {
  final p = _heart(Path(), 0.5, 0.52, 0.95);
  _heart(p, 0.5, 0.52, 0.6);
  return p
    ..moveTo(0.22, 0.42)
    ..quadraticBezierTo(0.22, 0.32, 0.3, 0.3);
}

Path gift() {
  final p = Path()
    ..addRect(const Rect.fromLTRB(0.15, 0.42, 0.85, 0.92))
    ..addRect(const Rect.fromLTRB(0.1, 0.3, 0.9, 0.42));
  _line(p, 0.46, 0.3, 0.46, 0.92);
  _line(p, 0.54, 0.3, 0.54, 0.92);
  for (final (x, y) in const [
    (0.28, 0.56),
    (0.7, 0.56),
    (0.28, 0.78),
    (0.7, 0.78),
    (0.24, 0.36),
    (0.76, 0.36),
  ]) {
    _circle(p, x, y, 0.025);
  }
  return p
    ..moveTo(0.5, 0.3)
    ..quadraticBezierTo(0.22, 0.04, 0.3, 0.3)
    ..moveTo(0.5, 0.3)
    ..quadraticBezierTo(0.78, 0.04, 0.7, 0.3);
}

Path teacup() {
  final p = Path()
    ..moveTo(0.15, 0.45)
    ..lineTo(0.72, 0.45)
    ..quadraticBezierTo(0.72, 0.85, 0.44, 0.85)
    ..quadraticBezierTo(0.15, 0.85, 0.15, 0.45)
    ..addArc(
      Rect.fromCircle(center: const Offset(0.76, 0.58), radius: 0.1),
      -math.pi / 2,
      math.pi,
    );
  _line(p, 0.17, 0.52, 0.7, 0.52);
  _heart(p, 0.44, 0.66, 0.16);
  p.addOval(const Rect.fromLTRB(0.06, 0.88, 0.84, 0.96));
  return p
    ..moveTo(0.35, 0.38)
    ..quadraticBezierTo(0.45, 0.26, 0.35, 0.18)
    ..quadraticBezierTo(0.27, 0.1, 0.35, 0.04)
    ..moveTo(0.52, 0.38)
    ..quadraticBezierTo(0.62, 0.26, 0.52, 0.18)
    ..quadraticBezierTo(0.44, 0.1, 0.52, 0.04);
}

Path sprout() {
  final p = _line(Path(), 0.5, 0.88, 0.5, 0.45);
  _quad(p, 0.16, 0.9, 0.5, 0.8, 0.84, 0.9);
  _circle(p, 0.3, 0.92, 0.015);
  _circle(p, 0.68, 0.93, 0.015);
  p
    ..moveTo(0.5, 0.58)
    ..quadraticBezierTo(0.15, 0.58, 0.12, 0.28)
    ..quadraticBezierTo(0.45, 0.28, 0.5, 0.58)
    ..moveTo(0.5, 0.45)
    ..quadraticBezierTo(0.55, 0.12, 0.88, 0.1)
    ..quadraticBezierTo(0.88, 0.42, 0.5, 0.45);
  _line(p, 0.47, 0.55, 0.2, 0.32);
  return _line(p, 0.53, 0.43, 0.8, 0.16);
}

Path instantPhoto() {
  final p = Path()
    ..addRRect(
      RRect.fromLTRBR(0.15, 0.06, 0.85, 0.94, const Radius.circular(0.04)),
    )
    ..addRect(const Rect.fromLTRB(0.23, 0.14, 0.77, 0.66));
  _circle(p, 0.64, 0.28, 0.05);
  _poly(p, const [
    Offset(0.23, 0.6),
    Offset(0.38, 0.42),
    Offset(0.5, 0.54),
    Offset(0.6, 0.46),
    Offset(0.77, 0.62),
  ]);
  return _poly(p, const [
    Offset(0.3, 0.8),
    Offset(0.36, 0.76),
    Offset(0.42, 0.82),
    Offset(0.48, 0.77),
    Offset(0.54, 0.81),
  ]);
}

Path sleepyMoon() {
  final p = Path()
    ..moveTo(0.5, 0.12)
    ..arcToPoint(
      const Offset(0.5, 0.88),
      radius: const Radius.circular(0.38),
      clockwise: false,
    )
    ..arcToPoint(const Offset(0.5, 0.12), radius: const Radius.circular(0.43));
  _circle(p, 0.3, 0.46, 0.015);
  _quad(p, 0.24, 0.6, 0.3, 0.64, 0.36, 0.6);
  _poly(p, const [
    Offset(0.66, 0.1),
    Offset(0.8, 0.1),
    Offset(0.66, 0.24),
    Offset(0.8, 0.24),
  ]);
  _poly(p, const [
    Offset(0.84, 0.32),
    Offset(0.92, 0.32),
    Offset(0.84, 0.4),
    Offset(0.92, 0.4),
  ]);
  _sparkle(p, 0.78, 0.66, 0.06);
  return _circle(p, 0.88, 0.84, 0.02);
}

Path hourglass() {
  final p = Path()
    ..addRRect(
      RRect.fromLTRBR(0.18, 0.04, 0.82, 0.1, const Radius.circular(0.02)),
    )
    ..addRRect(
      RRect.fromLTRBR(0.18, 0.9, 0.82, 0.96, const Radius.circular(0.02)),
    );
  _line(p, 0.22, 0.1, 0.22, 0.9);
  _line(p, 0.78, 0.1, 0.78, 0.9);
  p
    ..moveTo(0.3, 0.1)
    ..quadraticBezierTo(0.3, 0.4, 0.47, 0.5)
    ..quadraticBezierTo(0.3, 0.6, 0.3, 0.9)
    ..moveTo(0.7, 0.1)
    ..quadraticBezierTo(0.7, 0.4, 0.53, 0.5)
    ..quadraticBezierTo(0.7, 0.6, 0.7, 0.9);
  _quad(p, 0.36, 0.3, 0.5, 0.36, 0.64, 0.3);
  _circle(p, 0.5, 0.58, 0.012);
  _circle(p, 0.5, 0.66, 0.012);
  return _quad(p, 0.35, 0.88, 0.5, 0.74, 0.65, 0.88);
}

Path teardrop() {
  final p = _drop(Path(), 0.5, 0.08, 0.9, 0.42);
  _quad(p, 0.38, 0.62, 0.38, 0.74, 0.46, 0.78);
  return _drop(p, 0.8, 0.54, 0.7, 0.08);
}

/// One small round bird on a wire, alone.
Path bird() {
  final p = _line(Path(), 0.02, 0.78, 0.98, 0.7);
  p
    ..moveTo(0.36, 0.72)
    ..cubicTo(0.24, 0.66, 0.26, 0.4, 0.46, 0.38)
    ..quadraticBezierTo(0.52, 0.24, 0.62, 0.3)
    ..quadraticBezierTo(0.7, 0.34, 0.68, 0.44)
    ..cubicTo(0.72, 0.56, 0.62, 0.72, 0.36, 0.72)
    ..moveTo(0.68, 0.36)
    ..lineTo(0.76, 0.39)
    ..lineTo(0.68, 0.42)
    ..moveTo(0.3, 0.6)
    ..lineTo(0.14, 0.66)
    ..lineTo(0.3, 0.68);
  _circle(p, 0.6, 0.36, 0.015);
  _quad(p, 0.38, 0.5, 0.48, 0.6, 0.6, 0.54);
  _line(p, 0.46, 0.72, 0.46, 0.76);
  return _line(p, 0.54, 0.72, 0.54, 0.75);
}

Path yarn() {
  final p = _circle(Path(), 0.44, 0.46, 0.34);
  _quad(p, 0.14, 0.34, 0.44, 0.5, 0.7, 0.22);
  _quad(p, 0.12, 0.52, 0.48, 0.68, 0.78, 0.42);
  _quad(p, 0.28, 0.76, 0.54, 0.58, 0.58, 0.14);
  _quad(p, 0.2, 0.22, 0.3, 0.5, 0.18, 0.66);
  _line(p, 0.6, 0.56, 0.7, 0.66);
  p
    ..moveTo(0.7, 0.7)
    ..cubicTo(0.84, 0.76, 0.74, 0.92, 0.96, 0.94);
  _line(p, 0.86, 0.1, 0.62, 0.36);
  return _line(p, 0.92, 0.14, 0.68, 0.4);
}

Path alarmClock() {
  final p = _circle(Path(), 0.5, 0.56, 0.3)
    ..addArc(
      Rect.fromCircle(center: const Offset(0.27, 0.22), radius: 0.11),
      math.pi * 0.75,
      math.pi,
    )
    ..addArc(
      Rect.fromCircle(center: const Offset(0.73, 0.22), radius: 0.11),
      -math.pi * 0.75,
      math.pi,
    );
  for (var i = 0; i < 12; i++) {
    final a = i * math.pi / 6;
    final r = i % 3 == 0 ? 0.2 : 0.23;
    _line(
      p,
      0.5 + r * math.cos(a),
      0.56 + r * math.sin(a),
      0.5 + 0.26 * math.cos(a),
      0.56 + 0.26 * math.sin(a),
    );
  }
  _line(p, 0.32, 0.8, 0.24, 0.94);
  _line(p, 0.68, 0.8, 0.76, 0.94);
  _line(p, 0.5, 0.56, 0.5, 0.42);
  _line(p, 0.5, 0.56, 0.62, 0.62);
  _line(p, 0.04, 0.46, 0.1, 0.6);
  _line(p, 0.02, 0.62, 0.08, 0.72);
  _line(p, 0.96, 0.46, 0.9, 0.6);
  return _line(p, 0.98, 0.62, 0.92, 0.72);
}

/// A string tied in a knot, with a little swearing above it.
Path knot() {
  final p = Path()
    ..moveTo(0.04, 0.78)
    ..cubicTo(0.3, 0.78, 0.46, 0.4, 0.6, 0.5)
    ..cubicTo(0.74, 0.6, 0.48, 0.78, 0.4, 0.6)
    ..cubicTo(0.32, 0.42, 0.62, 0.36, 0.68, 0.58)
    ..cubicTo(0.72, 0.72, 0.8, 0.8, 0.96, 0.76);
  _line(p, 0.04, 0.78, 0.02, 0.74);
  _line(p, 0.04, 0.78, 0.02, 0.82);
  _line(p, 0.96, 0.76, 0.98, 0.72);
  // "#!" above.
  _line(p, 0.32, 0.12, 0.3, 0.32);
  _line(p, 0.42, 0.12, 0.4, 0.32);
  _line(p, 0.26, 0.18, 0.46, 0.18);
  _line(p, 0.25, 0.26, 0.45, 0.26);
  _line(p, 0.58, 0.1, 0.57, 0.26);
  _circle(p, 0.565, 0.32, 0.015);
  return _sparkle(p, 0.76, 0.2, 0.07);
}

Path kettle() {
  final p = Path()
    ..moveTo(0.16, 0.86)
    ..lineTo(0.74, 0.86)
    ..quadraticBezierTo(0.78, 0.44, 0.45, 0.44)
    ..quadraticBezierTo(0.12, 0.44, 0.16, 0.86)
    ..close()
    ..addArc(const Rect.fromLTRB(0.25, 0.22, 0.65, 0.62), math.pi, math.pi);
  p.addOval(const Rect.fromLTRB(0.36, 0.4, 0.54, 0.47));
  _circle(p, 0.45, 0.38, 0.03);
  _line(p, 0.18, 0.74, 0.72, 0.74);
  _line(p, 0.72, 0.64, 0.86, 0.5);
  _line(p, 0.75, 0.7, 0.88, 0.56);
  return p
    ..moveTo(0.9, 0.44)
    ..quadraticBezierTo(0.98, 0.36, 0.9, 0.28)
    ..quadraticBezierTo(0.82, 0.2, 0.9, 0.12)
    ..moveTo(0.78, 0.34)
    ..quadraticBezierTo(0.84, 0.26, 0.78, 0.2)
    ..quadraticBezierTo(0.72, 0.14, 0.78, 0.06);
}

Path bigWave() {
  final p = Path()
    ..moveTo(0.05, 0.86)
    ..cubicTo(0.3, 0.86, 0.24, 0.14, 0.6, 0.14)
    ..cubicTo(0.9, 0.14, 0.96, 0.46, 0.75, 0.5)
    ..quadraticBezierTo(0.6, 0.5, 0.65, 0.35)
    ..moveTo(0.22, 0.72)
    ..cubicTo(0.3, 0.5, 0.36, 0.3, 0.56, 0.24)
    ..moveTo(0.34, 0.78)
    ..quadraticBezierTo(0.4, 0.56, 0.5, 0.46);
  _line(p, 0.05, 0.86, 0.95, 0.86);
  _line(p, 0.6, 0.94, 0.9, 0.94);
  _circle(p, 0.86, 0.1, 0.02);
  _circle(p, 0.94, 0.2, 0.015);
  return _drop(p, 0.84, 0.62, 0.76, 0.06);
}

// ---------------------------------------------------------------------------
// Fillers

Path dot() => _circle(Path(), 0.5, 0.5, 0.14);

Path dash() => _line(Path(), 0.15, 0.62, 0.85, 0.38);

Path ring() => _circle(Path(), 0.5, 0.5, 0.32);

Path twinkle() => _sparkle(Path(), 0.5, 0.5, 0.42);

Path plus() {
  final p = _line(Path(), 0.5, 0.15, 0.5, 0.85);
  return _line(p, 0.15, 0.5, 0.85, 0.5);
}

Path tinyHeart() => _heart(Path(), 0.5, 0.52, 0.8);
