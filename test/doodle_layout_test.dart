import 'dart:math' as math;
import 'dart:ui';

import 'package:chirp_journal/services/backgrounds.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/widgets/backgrounds/doodle_layout.dart';
import 'package:chirp_journal/widgets/backgrounds/doodles.dart';
import 'package:flutter_test/flutter_test.dart';

MoodScene _scene({
  int score = 4,
  List<String> feelings = const [],
  int seed = 7,
}) => MoodScene(score: score, feelings: feelings, seed: seed);

/// Distance between two points in the tile, wrapping around its edges.
double _wrapped(Offset a, Offset b) {
  var dx = (a.dx - b.dx).abs(), dy = (a.dy - b.dy).abs();
  dx = math.min(dx, doodleTile - dx);
  dy = math.min(dy, doodleTile - dy);
  return math.sqrt(dx * dx + dy * dy);
}

void main() {
  test('every score has four doodles and every feeling has one', () {
    expect(scoreDoodles.keys.toSet(), {1, 2, 3, 4, 5});
    for (final set in scoreDoodles.values) {
      expect(set, hasLength(4));
    }
    for (final f in feelings) {
      expect(feelingDoodles.containsKey(f.id), isTrue, reason: f.id);
    }
    expect(collectionDoodles, isNotEmpty);
    expect(fillerDoodles, isNotEmpty);
  });

  test('doodle paths fit the unit box', () {
    const box = Rect.fromLTRB(-0.05, -0.05, 1.05, 1.05);
    final all = {
      for (final set in scoreDoodles.values) ...set,
      ...feelingDoodles.values,
      ...collectionDoodles,
      ...fillerDoodles,
    };
    for (final (i, build) in all.indexed) {
      final bounds = build().getBounds();
      expect(bounds.isEmpty, isFalse, reason: 'doodle $i is empty');
      expect(
        box.contains(bounds.topLeft) && box.contains(bounds.bottomRight),
        isTrue,
        reason: 'doodle $i bounds $bounds',
      );
    }
  });

  test('same scene gives same layout', () {
    final a = layoutDoodles(_scene());
    final b = layoutDoodles(_scene());
    expect(a, isNotEmpty);
    expect(a.length, b.length);
    for (var i = 0; i < a.length; i++) {
      expect(a[i].center, b[i].center);
      expect(a[i].size, b[i].size);
      expect(a[i].angle, b[i].angle);
      expect(a[i].doodle, same(b[i].doodle));
    }
  });

  test('different seeds differ', () {
    final a = layoutDoodles(_scene(seed: 1)).map((d) => d.center).toList();
    final b = layoutDoodles(_scene(seed: 2)).map((d) => d.center).toList();
    expect(a, isNot(b));
  });

  test('centres stay inside the tile', () {
    for (final d in layoutDoodles(_scene())) {
      expect(d.center.dx, inInclusiveRange(0, doodleTile));
      expect(d.center.dy, inInclusiveRange(0, doodleTile));
    }
  });

  test('doodles never overlap, even across tile edges', () {
    final placed = layoutDoodles(_scene());
    for (var i = 0; i < placed.length; i++) {
      for (var j = i + 1; j < placed.length; j++) {
        final room = (placed[i].size + placed[j].size) / 2;
        expect(
          _wrapped(placed[i].center, placed[j].center),
          greaterThanOrEqualTo(room),
          reason: 'doodles $i and $j overlap',
        );
      }
    }
  });

  test('the tile is densely packed', () {
    final placed = layoutDoodles(_scene());
    expect(placed.length, greaterThan(150));
    expect(placed.where((d) => d.kind == DoodleKind.filler), isNotEmpty);
  });

  test('mood doodles come from the score set', () {
    final placed = layoutDoodles(_scene(score: 2));
    final mood = placed.where((d) => d.kind == DoodleKind.mood).toList();
    expect(mood, isNotEmpty);
    for (final d in mood) {
      expect(scoreDoodles[2], contains(d.doodle));
    }
  });

  test('nib collection appears on every mood', () {
    for (final s in [1, 2, 3, 4, 5]) {
      final placed = layoutDoodles(_scene(score: s));
      expect(
        placed.where((d) => d.kind == DoodleKind.collection),
        isNotEmpty,
        reason: 'score $s',
      );
    }
  });

  test('no feelings means no feeling doodles', () {
    final placed = layoutDoodles(_scene());
    expect(placed.any((d) => d.kind == DoodleKind.feeling), isFalse);
  });

  test('feelings mix in with their own doodles', () {
    final placed = layoutDoodles(_scene(feelings: ['calm', 'grateful']));
    final mine = placed.where((d) => d.kind == DoodleKind.feeling).toList();
    expect(mine, isNotEmpty);
    expect(mine.map((d) => d.doodle).toSet(), {
      feelingDoodles['calm'],
      feelingDoodles['grateful'],
    });
  });

  test('sizes and angles in range', () {
    for (final d in layoutDoodles(_scene(feelings: ['calm']))) {
      expect(d.size, inInclusiveRange(4, 44));
      expect(d.angle.abs(), lessThanOrEqualTo(25 * math.pi / 180));
    }
  });

  test('unknown score gives an empty tile', () {
    expect(layoutDoodles(_scene(score: 9)), isEmpty);
  });
}
