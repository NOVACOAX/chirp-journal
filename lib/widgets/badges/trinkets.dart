// Badge art. Artwork, licensed like Nib under CC BY-NC-SA 4.0,
// not the GPL: no commercial use. See NOTICE.md.

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:chirp_journal/services/badges.dart';

// The shiny things Nib keeps in the badge nests. Each is drawn in a
// 100 × 100 box (its base near the bottom, where the nest tucks round it)
// and scaled down to the unit box for the metal outline.

/// Outline ink, shared with the nest and sparkles.
const Color trinketInk = Color(0xFF3A2F2A);

/// The trinket's metal outline in the unit box (0..1): filled with the
/// tier's metal, stroked in [trinketInk] and used to clip the glint.
///
/// Built once per kind and shared, since badges repaint every frame while
/// they twinkle: don't change the path you get back.
Path trinketPath(BadgeKind kind) => _trinketPaths[kind] ??= switch (kind) {
  BadgeKind.streak => _lantern(),
  BadgeKind.entries => _penNib(),
  BadgeKind.moods => _moodRing(),
  BadgeKind.photos => _locket(),
  BadgeKind.prompts => _key(),
  BadgeKind.weekends => _pocketWatch(),
}.shift(Offset(0, _settle(kind))).transform(_scale(0.01));

final Map<BadgeKind, Path> _trinketPaths = {};

/// How far each trinket is lowered from where it's drawn, so its base sits
/// down in the nest.
double _settle(BadgeKind kind) => switch (kind) {
  BadgeKind.moods => 4,
  BadgeKind.photos => 9,
  BadgeKind.prompts => 9,
  BadgeKind.weekends => 5,
  _ => 0,
};

/// One turn of the pocket watch's minute hand; the hour hand takes 12.
const Duration watchMinutePeriod = Duration(minutes: 1);

/// The waves the lantern flame's flicker is made of: sway, then height.
/// [badgeMotionLoop] is a whole number of each, so the loop has no jump.
const List<Duration> flamePeriods = [
  Duration(milliseconds: 1400),
  Duration(milliseconds: 900),
  Duration(milliseconds: 600),
  Duration(milliseconds: 1200),
  Duration(milliseconds: 700),
];

/// Turns [t] into the angle of a wave with [period], in radians.
double _wave(Duration t, Duration period) => math.sin(
  2 *
      math.pi *
      (t.inMicroseconds % period.inMicroseconds) /
      period.inMicroseconds,
);

// The resting hands point to ten past ten (see _pocketWatchDetails).
const Offset _hourRest = Offset(-10, -6);
const Offset _minuteRest = Offset(9, -13);

/// Clockwise from 12 o'clock, in radians.
double _clockAngle(Offset v) => math.atan2(v.dx, -v.dy);

/// The pocket watch's hand angles at [t], clockwise from 12 in radians.
/// The minute hand turns once a [watchMinutePeriod], the hour hand 1/12 as
/// fast; both start from the resting ten past ten at zero.
({double minute, double hour}) watchHands(Duration t) {
  final period = watchMinutePeriod.inMicroseconds;
  final hourPeriod = period * 12;
  final hour = (t.inMicroseconds % hourPeriod) / hourPeriod;
  final minute = (t.inMicroseconds % period) / period;
  return (
    minute: _clockAngle(_minuteRest) + 2 * math.pi * minute,
    hour: _clockAngle(_hourRest) + 2 * math.pi * hour,
  );
}

/// The lantern flame's sway about its base (radians, a few degrees) and its
/// height (about ±7%) at [t]: out-of-step waves, so it never looks
/// mechanical. At zero it's at rest, upright and full height.
({double angle, double scale}) flameFlicker(Duration t) {
  const p = flamePeriods;
  return (
    angle:
        0.05 * _wave(t, p[0]) + 0.025 * _wave(t, p[1]) + 0.012 * _wave(t, p[2]),
    scale: 1 + 0.045 * _wave(t, p[3]) + 0.025 * _wave(t, p[4]),
  );
}

/// Strokes, highlights and non-metal parts drawn over the metal, in a box of
/// [size] at the canvas origin. [tier] null means not earned: greys only.
void paintTrinketDetails(
  Canvas canvas,
  Size size,
  BadgeKind kind,
  BadgeTier? tier, {
  Duration? time,
}) {
  final c = _Colours(earned: tier != null);
  // Only earned trinkets move; null draws the resting pose.
  final now = tier == null ? null : time;
  canvas.save();
  canvas.scale(size.width / 100, size.height / 100);
  canvas.translate(0, _settle(kind));
  switch (kind) {
    case BadgeKind.streak:
      _lanternDetails(canvas, c, now);
    case BadgeKind.entries:
      _penNibDetails(canvas);
    case BadgeKind.moods:
      _moodRingDetails(canvas, c);
    case BadgeKind.photos:
      _locketDetails(canvas, c);
    case BadgeKind.prompts:
      _keyDetails(canvas);
    case BadgeKind.weekends:
      _pocketWatchDetails(canvas, c, now);
  }
  canvas.restore();
}

/// The non-metal colours, or their greys when the badge isn't earned.
class _Colours {
  const _Colours({required this.earned});

  final bool earned;

  Color of(int argb) {
    final c = Color(argb);
    if (earned) return c;
    final l = 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;
    return Color.from(alpha: c.a, red: l, green: l, blue: l);
  }
}

Paint _ink([double width = 3]) => Paint()
  ..style = PaintingStyle.stroke
  ..color = trinketInk
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

Paint _fill(Color colour) => Paint()..color = colour;

/// The soft white highlight stroke on the metal.
Paint _highlight([double width = 3]) => Paint()
  ..style = PaintingStyle.stroke
  ..color = const Color(0xB3FFFFFF)
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round;

Path _curve(double x0, double y0, double cx, double cy, double x1, double y1) =>
    Path()
      ..moveTo(x0, y0)
      ..quadraticBezierTo(cx, cy, x1, y1);

Path _circle(Offset centre, double r) =>
    Path()..addOval(Rect.fromCircle(center: centre, radius: r));

/// A circle with a round hole: rings, bails and bows.
Path _ring(Offset centre, double outer, double inner) => Path.combine(
  PathOperation.difference,
  _circle(centre, outer),
  _circle(centre, inner),
);

Path _union(List<Path> parts) =>
    parts.reduce((a, b) => Path.combine(PathOperation.union, a, b));

Path _rrect(double l, double t, double r, double b, double radius) =>
    Path()..addRRect(RRect.fromLTRBR(l, t, r, b, Radius.circular(radius)));

Float64List _scale(double k) => Float64List.fromList([
  k, 0, 0, 0, //
  0, k, 0, 0,
  0, 0, 1, 0,
  0, 0, 0, 1,
]);

// Streak: a little brass lantern keeping its flame going.

const Rect _lanternWindow = Rect.fromLTRB(37, 39, 63, 77);

/// Where the flame stands; it sways and stretches about this point.
const Offset _flameBase = Offset(50, 73);

// The lantern's flame, an orange drop with a yellow heart. Built once; the
// flicker moves the canvas, not the paths.
final Path _flame = Path()
  ..moveTo(50, 45)
  ..quadraticBezierTo(60, 58, 57, 66)
  ..quadraticBezierTo(54, 73, 50, 73)
  ..quadraticBezierTo(46, 73, 43, 66)
  ..quadraticBezierTo(40, 58, 50, 45)
  ..close();
final Path _heart = Path()
  ..moveTo(50, 56)
  ..quadraticBezierTo(55, 63, 53.5, 67)
  ..quadraticBezierTo(52, 70, 50, 70)
  ..quadraticBezierTo(48, 70, 46.5, 67)
  ..quadraticBezierTo(45, 63, 50, 56)
  ..close();

Path _lantern() => _union([
  _ring(const Offset(50, 15), 9, 4.5),
  Path()
    ..moveTo(40, 23)
    ..lineTo(60, 23)
    ..lineTo(72, 34)
    ..lineTo(28, 34)
    ..close(),
  Path.combine(
    PathOperation.difference,
    _rrect(30, 33, 70, 83, 3),
    _rrect(
      _lanternWindow.left,
      _lanternWindow.top,
      _lanternWindow.right,
      _lanternWindow.bottom,
      2,
    ),
  ),
  _rrect(25, 82, 75, 92, 4),
]);

void _lanternDetails(Canvas canvas, _Colours c, Duration? time) {
  final window = RRect.fromRectAndRadius(
    _lanternWindow,
    const Radius.circular(2),
  );
  canvas.drawRRect(
    window,
    Paint()
      ..shader = Gradient.radial(const Offset(50, 62), 24, [
        c.of(0xFFFFF4C2),
        c.of(0xFFFBD98A),
      ]),
  );
  // The flame: an orange drop with a yellow heart.
  // It flickers about its base: a small sway and a change in height.
  final flicker = flameFlicker(time ?? Duration.zero);
  canvas.save();
  canvas.translate(_flameBase.dx, _flameBase.dy);
  canvas.rotate(flicker.angle);
  canvas.scale(1, flicker.scale);
  canvas.translate(-_flameBase.dx, -_flameBase.dy);
  canvas.drawPath(_flame, _fill(c.of(0xFFF28A2E)));
  canvas.drawPath(_heart, _fill(c.of(0xFFFFD84D)));
  canvas.drawPath(_flame, _ink(2));
  canvas.restore();
  canvas.drawRRect(window, _ink(2.5));
  // The base's rim.
  canvas.drawLine(const Offset(31, 87), const Offset(69, 87), _ink(2));
  canvas.drawPath(_curve(33, 74, 33, 50, 33, 40), _highlight());
  canvas.drawPath(_curve(36, 31, 40, 27, 44, 26), _highlight(2.5));
}

// Entries: a fountain pen nib.

Path _penNib() => Path()
  ..moveTo(50, 8)
  ..lineTo(73, 44)
  ..quadraticBezierTo(74, 70, 58, 88)
  ..lineTo(50, 94)
  ..lineTo(42, 88)
  ..quadraticBezierTo(26, 70, 27, 44)
  ..close();

void _penNibDetails(Canvas canvas) {
  canvas.drawLine(const Offset(50, 52), const Offset(50, 92), _ink());
  canvas.drawCircle(const Offset(50, 48), 5, _fill(trinketInk));
  canvas.drawPath(_curve(38, 30, 44, 22, 50, 18), _highlight());
}

// Moods: a mood ring, its stone shifting colour.

const Offset _ringCentre = Offset(50, 64);
const Rect _stone = Rect.fromLTRB(35, 11, 65, 37);

Path _moodRing() => _union([
  _ring(_ringCentre, 28, 19),
  // The setting the stone sits in.
  Path()
    ..moveTo(34, 27)
    ..lineTo(66, 27)
    ..lineTo(59, 42)
    ..lineTo(41, 42)
    ..close(),
]);

void _moodRingDetails(Canvas canvas, _Colours c) {
  canvas.drawOval(
    _stone,
    Paint()
      ..shader = Gradient.linear(
        _stone.topLeft,
        _stone.bottomRight,
        [c.of(0xFF4FD1C5), c.of(0xFF4A7FE0), c.of(0xFF8A5CD6)],
        const [0, 0.5, 1],
      ),
  );
  canvas.drawOval(_stone, _ink(2.5));
  canvas.drawPath(_curve(41, 21, 44, 16, 50, 15), _highlight(3));
  canvas.drawCircle(const Offset(57, 20), 1.8, _fill(const Color(0xCCFFFFFF)));
  canvas.drawArc(
    Rect.fromCircle(center: _ringCentre, radius: 24),
    math.pi * 0.72,
    math.pi * 0.5,
    false,
    _highlight(),
  );
}

// Photos: a locket, open on a tiny photo.

const Offset _lid = Offset(28, 64);
const Offset _back = Offset(72, 64);

Path _locket() => _union([
  _circle(_lid, 21),
  _circle(_back, 21),
  _rrect(46, 59, 54, 69, 2),
  _ring(const Offset(72, 38), 6.5, 3),
]);

void _locketDetails(Canvas canvas, _Colours c) {
  // Inside the lid: an engraved rim.
  canvas.drawCircle(_lid, 14, _ink(2));
  canvas.drawPath(_curve(17, 58, 19, 51, 25, 48), _highlight());
  // Inside the back: the photo, sky over a green hill with a sun.
  final photo = Rect.fromCircle(center: _back, radius: 14.5);
  canvas.save();
  canvas.clipPath(Path()..addOval(photo));
  canvas.drawRect(photo, _fill(c.of(0xFFBFE3F2)));
  canvas.drawCircle(const Offset(77, 57), 3.5, _fill(c.of(0xFFFFD84D)));
  canvas.drawPath(
    Path()
      ..moveTo(photo.left, 70)
      ..quadraticBezierTo(70, 60, photo.right, 68)
      ..lineTo(photo.right, photo.bottom)
      ..lineTo(photo.left, photo.bottom)
      ..close(),
    _fill(c.of(0xFF7BBF6A)),
  );
  canvas.restore();
  canvas.drawOval(photo, _ink(2.5));
  // The hinge between the halves.
  canvas.drawLine(const Offset(50, 60), const Offset(50, 68), _ink(2));
}

// Prompts: an old key, lying across the nest.

const Offset _keyPivot = Offset(50, 52);
const double _keyTilt = math.pi / 4.5;

Path _key() {
  final flat = _union([
    _ring(const Offset(20, 50), 15, 7),
    _rrect(33, 44, 41, 56, 2),
    _rrect(38, 46.5, 92, 53.5, 3),
    // The bit, with one notch.
    Path.combine(
      PathOperation.difference,
      _rrect(70, 50, 88, 70, 2),
      _rrect(76.5, 59, 81.5, 71, 1),
    ),
  ]);
  return flat.transform(_rotation(_keyTilt, _keyPivot));
}

void _keyDetails(Canvas canvas) {
  canvas.save();
  canvas.translate(_keyPivot.dx, _keyPivot.dy);
  canvas.rotate(_keyTilt);
  canvas.translate(-_keyPivot.dx, -_keyPivot.dy);
  canvas.drawPath(_curve(10, 46, 12, 39, 18, 37), _highlight());
  canvas.drawLine(
    const Offset(45, 48.5),
    const Offset(66, 48.5),
    _highlight(2),
  );
  canvas.drawLine(const Offset(37, 45), const Offset(37, 55), _ink(2));
  canvas.restore();
}

/// Rotates by [angle] (clockwise on screen) about [pivot].
Float64List _rotation(double angle, Offset pivot) {
  final cos = math.cos(angle), sin = math.sin(angle);
  return Float64List.fromList([
    cos, sin, 0, 0, //
    -sin, cos, 0, 0,
    0, 0, 1, 0,
    pivot.dx - cos * pivot.dx + sin * pivot.dy,
    pivot.dy - sin * pivot.dx - cos * pivot.dy,
    0,
    1,
  ]);
}

// Weekends: a pocket watch.

const Offset _watchCentre = Offset(50, 59);

Path _pocketWatch() => _union([
  _circle(_watchCentre, 31),
  _rrect(44, 20, 56, 30, 2),
  _ring(const Offset(50, 14), 8, 4),
]);

void _pocketWatchDetails(Canvas canvas, _Colours c, Duration? time) {
  final face = Rect.fromCircle(center: _watchCentre, radius: 23);
  canvas.drawOval(face, _fill(c.of(0xFFFFF8E7)));
  canvas.drawOval(face, _ink(2.5));
  // Hour marks at 12, 3, 6 and 9.
  for (var i = 0; i < 4; i++) {
    final a = i * math.pi / 2;
    final dir = Offset(math.sin(a), -math.cos(a));
    canvas.drawLine(
      _watchCentre + dir * 18,
      _watchCentre + dir * 21,
      _ink(2.5),
    );
  }
  // Hands at ten past ten, the watchmaker's smile, turning when earned.
  final hands = watchHands(time ?? Duration.zero);
  _hand(canvas, hands.hour, _hourRest.distance, _ink(3));
  _hand(canvas, hands.minute, _minuteRest.distance, _ink(2.5));
  canvas.drawCircle(_watchCentre, 2.5, _fill(trinketInk));
  canvas.drawArc(
    Rect.fromCircle(center: _watchCentre, radius: 27),
    math.pi * 1.05,
    math.pi * 0.4,
    false,
    _highlight(),
  );
  canvas.drawLine(const Offset(44, 25), const Offset(56, 25), _ink(2));
}

/// One watch hand of [length], [angle] clockwise from 12.
void _hand(Canvas canvas, double angle, double length, Paint paint) {
  canvas.save();
  canvas.translate(_watchCentre.dx, _watchCentre.dy);
  canvas.rotate(angle);
  canvas.drawLine(Offset.zero, Offset(0, -length), paint);
  canvas.restore();
}
