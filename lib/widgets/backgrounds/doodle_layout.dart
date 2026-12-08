// Mood background layout. Part of the background artwork, licensed like Nib
// under CC BY-NC-SA 4.0, not the GPL: no commercial use. See NOTICE.md.

import 'dart:math' as math;
import 'dart:ui';

import 'package:chirp_journal/services/backgrounds.dart';
import 'package:chirp_journal/widgets/backgrounds/doodles.dart';

/// Side of the square tile the background repeats, in logical pixels.
const double doodleTile = 360;

/// Where a placed doodle came from.
enum DoodleKind { mood, feeling, collection, filler }

/// One doodle placed in the tile.
class PlacedDoodle {
  const PlacedDoodle({
    required this.doodle,
    required this.center,
    required this.size,
    required this.angle,
    required this.kind,
  });

  final DoodleBuilder doodle;

  /// Inside the tile (0..[doodleTile] on both axes). Doodles near an edge
  /// spill over and must also be drawn one tile across.
  final Offset center;

  /// Width and height in logical pixels.
  final double size;

  /// Rotation in radians.
  final double angle;

  final DoodleKind kind;
}

/// One size band of doodles, packed largest first.
class _Tier {
  const _Tier(
    this.min,
    this.max,
    this.tries,
    this.gap,
    this.mood,
    this.feeling,
  );
  final double min, max;
  final int tries;

  /// Space kept clear around each doodle.
  final double gap;

  /// Chances (out of 100) the doodle comes from the mood or the feelings;
  /// the rest come from Nib's collection.
  final int mood, feeling;
}

const List<_Tier> _tiers = [
  _Tier(36, 44, 120, 4, 70, 30),
  _Tier(26, 32, 700, 3, 40, 25),
  _Tier(16, 20, 1200, 3, 25, 15),
];
const double _fillerMin = 4, _fillerMax = 7, _fillerGap = 2.5;
const int _fillerTries = 3000;
const double _maxAngle = 25 * math.pi / 180;

/// The doodles for one tile of [scene]'s background: big mood doodles
/// first, then smaller ones and fillers in the gaps. Distances wrap around
/// the tile's edges, so tiles join without seams. Same scene, same result.
List<PlacedDoodle> layoutDoodles(MoodScene scene) {
  final moodSet = scoreDoodles[scene.score];
  if (moodSet == null) return const [];
  final rng = math.Random(scene.seed);
  final placed = <PlacedDoodle>[];
  var nextFeeling = 0;

  bool fits(Offset c, double size, double gap) {
    for (final p in placed) {
      var dx = (p.center.dx - c.dx).abs();
      var dy = (p.center.dy - c.dy).abs();
      dx = math.min(dx, doodleTile - dx);
      dy = math.min(dy, doodleTile - dy);
      final room = (p.size + size) / 2 + gap;
      if (dx * dx + dy * dy < room * room) return false;
    }
    return true;
  }

  void place(
    double min,
    double max,
    int tries,
    double gap,
    (DoodleBuilder, DoodleKind) Function() pick,
  ) {
    for (var i = 0; i < tries; i++) {
      final size = min + rng.nextDouble() * (max - min);
      final c = Offset(
        rng.nextDouble() * doodleTile,
        rng.nextDouble() * doodleTile,
      );
      final angle = (rng.nextDouble() * 2 - 1) * _maxAngle;
      if (!fits(c, size, gap)) continue;
      final (doodle, kind) = pick();
      placed.add(
        PlacedDoodle(
          doodle: doodle,
          center: c,
          size: size,
          angle: angle,
          kind: kind,
        ),
      );
    }
  }

  for (final tier in _tiers) {
    place(tier.min, tier.max, tier.tries, tier.gap, () {
      final roll = rng.nextInt(100);
      final hasFeelings = scene.feelings.isNotEmpty;
      if (roll < tier.mood + (hasFeelings ? 0 : tier.feeling)) {
        return (moodSet[rng.nextInt(moodSet.length)], DoodleKind.mood);
      }
      if (hasFeelings && roll < tier.mood + tier.feeling) {
        final id = scene.feelings[nextFeeling++ % scene.feelings.length];
        final doodle = feelingDoodles[id];
        if (doodle != null) return (doodle, DoodleKind.feeling);
      }
      return (
        collectionDoodles[rng.nextInt(collectionDoodles.length)],
        DoodleKind.collection,
      );
    });
  }
  place(_fillerMin, _fillerMax, _fillerTries, _fillerGap, () {
    return (
      fillerDoodles[rng.nextInt(fillerDoodles.length)],
      DoodleKind.filler,
    );
  });
  return placed;
}
