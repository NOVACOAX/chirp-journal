// Mood background painter. Part of the background artwork, licensed like Nib
// under CC BY-NC-SA 4.0, not the GPL: no commercial use. See NOTICE.md.

import 'dart:collection';
import 'dart:ui' as ui;

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/backgrounds.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/backgrounds/doodle_layout.dart';
import 'package:flutter/material.dart';

/// On the `CustomPaint` that draws the doodles, so tests can find it.
const Key moodBackgroundPaintKey = ValueKey('mood-background-paint');

const double _strokeWidth = 1.2;

/// The doodle line colour for [score] on [scheme]. Kept faint so body text
/// stays at 7:1 contrast or better over it.
Color doodleStroke(int score, ColorScheme scheme) {
  final mood = moodScore(score);
  // "Okay" is near-grey and too pale on light surfaces; use the text colour.
  if (mood == null || mood.value == 3) {
    return scheme.onSurface.withValues(alpha: 0.14);
  }
  final dark = scheme.brightness == Brightness.dark;
  return mood.color(scheme.brightness).withValues(alpha: dark ? 0.26 : 0.34);
}

/// Faint doodles behind an entry, chosen and coloured by its mood. Draws
/// nothing when the entry has no mood, the setting is off, the entry has its
/// background switched off, or high contrast is on.
class MoodBackground extends StatelessWidget {
  const MoodBackground({super.key, required this.entry});

  final JournalModel entry;

  @override
  Widget build(BuildContext context) {
    final scene = moodScene(entry, settingOn: appData.value.moodBackgrounds);
    if (scene == null || MediaQuery.highContrastOf(context)) {
      return const SizedBox.shrink();
    }
    final stroke = doodleStroke(scene.score, Theme.of(context).colorScheme);
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          key: moodBackgroundPaintKey,
          painter: _DoodlePainter(scene, stroke),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _DoodlePainter extends CustomPainter {
  _DoodlePainter(this.scene, this.stroke);

  final MoodScene scene;
  final Color stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final tile = _tilePicture(scene, stroke);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (var y = 0.0; y < size.height; y += doodleTile) {
      for (var x = 0.0; x < size.width; x += doodleTile) {
        canvas.save();
        canvas.translate(x, y);
        canvas.drawPicture(tile);
        canvas.restore();
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DoodlePainter old) =>
      old.scene != scene || old.stroke != stroke;
}

/// Recently drawn tiles, so reopening an entry or rebuilding the editor
/// doesn't lay the tile out again.
final LinkedHashMap<(MoodScene, Color), ui.Picture> _tiles = LinkedHashMap();
const int _maxTiles = 4;

/// [d]'s path at its real size, turned and moved into place (plus [shift]).
/// The path itself is scaled, not the canvas: scaling the canvas makes the
/// renderer work out curves at unit size, so circles come out as polygons.
Path placedPath(PlacedDoodle d, Offset shift) {
  final c = d.center + shift;
  final m = Matrix4.identity()
    ..translateByDouble(c.dx, c.dy, 0, 1)
    ..rotateZ(d.angle)
    ..translateByDouble(-d.size / 2, -d.size / 2, 0, 1)
    ..scaleByDouble(d.size, d.size, 1, 1);
  return d.doodle().transform(m.storage);
}

ui.Picture _tilePicture(MoodScene scene, Color stroke) {
  final key = (scene, stroke);
  final cached = _tiles.remove(key);
  if (cached != null) return _tiles[key] = cached;

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  const bounds = Rect.fromLTWH(0, 0, doodleTile, doodleTile);
  canvas.clipRect(bounds);
  final paint = Paint()
    ..style = PaintingStyle.stroke
    ..color = stroke
    ..strokeWidth = _strokeWidth
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  for (final d in layoutDoodles(scene)) {
    // A doodle near an edge spills into the next tile, so draw it again one
    // tile across to keep the seams invisible.
    for (final dy in const [-doodleTile, 0.0, doodleTile]) {
      for (final dx in const [-doodleTile, 0.0, doodleTile]) {
        final shift = Offset(dx, dy);
        if (!bounds.inflate(d.size).contains(d.center + shift)) continue;
        canvas.drawPath(placedPath(d, shift), paint);
      }
    }
  }
  final picture = recorder.endRecording();
  _tiles[key] = picture;
  if (_tiles.length > _maxTiles) _tiles.remove(_tiles.keys.first);
  return picture;
}
