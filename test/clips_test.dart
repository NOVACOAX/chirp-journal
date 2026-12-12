import 'dart:math';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/clips.dart';
import 'package:flutter_test/flutter_test.dart';

JournalModel clip(
  DateTime day, {
  DateTime? updated,
  bool deleted = false,
  String? id,
}) {
  final e = JournalModel(
    id: id ?? '${day.millisecondsSinceEpoch}${updated?.millisecond ?? 0}',
    timestamp: DateTime(day.year, day.month, day.day, 12),
    videos: ['clip_x.mp4'],
    kind: clipKind,
    updatedAt: updated,
  );
  if (deleted) e.markDeleted(DateTime(2026, 12, 30));
  return e;
}

void main() {
  test('isClip reads the kind', () {
    expect(clip(DateTime(2026, 12, 1)).isClip, isTrue);
    expect(JournalModel(id: '1', kind: 'rant').isClip, isFalse);
    expect(JournalModel(id: '2').isClip, isFalse);
  });

  test('clipForDay picks newest', () {
    final day = DateTime(2026, 12, 5);
    final older = clip(day, updated: DateTime(2026, 12, 5, 9), id: 'a');
    final newer = clip(day, updated: DateTime(2026, 12, 5, 21), id: 'b');
    expect(clipForDay([older, newer], day)!.id, 'b');
    expect(clipForDay([newer, older], day)!.id, 'b');
    expect(clipForDay([older], DateTime(2026, 12, 6)), isNull);
  });

  test('clipForDay ignores tombstones', () {
    final day = DateTime(2026, 12, 5);
    expect(clipForDay([clip(day, deleted: true)], day), isNull);
  });

  test('clipsOnDay lists every live clip of that day', () {
    final day = DateTime(2026, 12, 5);
    final list = [
      clip(day, id: 'a'),
      clip(day, id: 'b'),
      clip(day, id: 'c', deleted: true),
      clip(DateTime(2026, 12, 6), id: 'd'),
    ];
    expect(clipsOnDay(list, day).map((e) => e.id), ['a', 'b']);
  });

  test('clipsByDay is inclusive and one per day', () {
    final list = [
      clip(DateTime(2026, 11, 30), id: 'out'),
      clip(DateTime(2026, 12, 1), id: 'a1', updated: DateTime(2026, 12, 1, 8)),
      clip(DateTime(2026, 12, 1), id: 'a2', updated: DateTime(2026, 12, 1, 9)),
      clip(DateTime(2026, 12, 3), id: 'c'),
      clip(DateTime(2026, 12, 4), id: 'out2'),
    ];
    final map = clipsByDay(list, DateTime(2026, 12, 1), DateTime(2026, 12, 3));
    expect(map.keys, [DateTime(2026, 12, 1), DateTime(2026, 12, 3)]);
    expect(map[DateTime(2026, 12, 1)]!.id, 'a2');
  });

  test('clipFileName format', () {
    final name = clipFileName(DateTime(2026, 12, 12), Random(1));
    expect(name, matches(RegExp(r'^clip_2026-12-12_[0-9a-f]{8}\.mp4$')));
  });
}
