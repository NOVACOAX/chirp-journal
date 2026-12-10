// Badge art. Artwork, licensed like Nib under CC BY-NC-SA 4.0,
// not the GPL: no commercial use. See NOTICE.md.

import 'dart:typed_data';
import 'dart:ui';

import 'package:chirp_journal/services/badges.dart';

/// The trinkets Nib keeps in the badge nests, drawn in a 100 × 100 box and
/// scaled to the unit box.

/// Outline ink, shared with the nest and sparkles.
const Color trinketInk = Color(0xFF3A2F2A);

/// The trinket's metal outline in the unit box (0..1): filled with the
/// tier's metal, stroked in [trinketInk] and used to clip the glint.
Path trinketPath(BadgeKind kind) => _penNib();

/// Strokes, highlights and non-metal parts drawn over the metal, in a box of
/// [size] at the canvas origin. [tier] null means not earned: greys only.
void paintTrinketDetails(
  Canvas canvas,
  Size size,
  BadgeKind kind,
  BadgeTier? tier,
) {
  canvas.save();
  canvas.scale(size.width / 100, size.height / 100);
  _penNibDetails(canvas, tier);
  canvas.restore();
}

Paint _ink([double width = 3]) => Paint()
  ..style = PaintingStyle.stroke
  ..color = trinketInk
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

Paint _highlight([double width = 3]) => Paint()
  ..style = PaintingStyle.stroke
  ..color = const Color(0xB3FFFFFF)
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round;

Path _unit(Path p) => p.transform(_toUnit);

final Float64List _toUnit = Float64List.fromList([
  0.01, 0, 0, 0, //
  0, 0.01, 0, 0,
  0, 0, 1, 0,
  0, 0, 0, 1,
]);

// Entries: a fountain pen nib.
Path _penNib() => _unit(
  Path()
    ..moveTo(50, 8)
    ..lineTo(73, 44)
    ..quadraticBezierTo(74, 70, 58, 88)
    ..lineTo(50, 94)
    ..lineTo(42, 88)
    ..quadraticBezierTo(26, 70, 27, 44)
    ..close(),
);

void _penNibDetails(Canvas canvas, BadgeTier? tier) {
  canvas.drawLine(const Offset(50, 52), const Offset(50, 92), _ink());
  canvas.drawCircle(const Offset(50, 48), 5, Paint()..color = trinketInk);
  canvas.drawPath(
    Path()
      ..moveTo(38, 30)
      ..quadraticBezierTo(44, 22, 50, 18),
    _highlight(),
  );
}
