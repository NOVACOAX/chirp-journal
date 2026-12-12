import 'dart:math';

import 'package:chirp_journal/models/journal_model.dart';

/// The `kind` of a One second a day clip entry.
const String clipKind = 'clip';

DateTime _day(DateTime t) {
  final l = t.toLocal();
  return DateTime(l.year, l.month, l.day);
}

bool _liveClip(JournalModel e) =>
    e.isClip && !e.isDeleted && e.timestamp != null;

/// Every live clip for the local [day]. Two phones can each save one
/// before they sync, so there may be more than one.
List<JournalModel> clipsOnDay(Iterable<JournalModel> clips, DateTime day) {
  final d = _day(day);
  return [
    for (final e in clips)
      if (_liveClip(e) && _day(e.timestamp!) == d) e,
  ];
}

/// The clip shown for [day]: the live one changed last.
JournalModel? clipForDay(Iterable<JournalModel> clips, DateTime day) {
  JournalModel? best;
  for (final e in clipsOnDay(clips, day)) {
    if (best == null || e.updatedAt.isAfter(best.updatedAt)) best = e;
  }
  return best;
}

/// One clip per local day from [from] to [to], both inclusive, in date
/// order (the newest clip when a day has several).
Map<DateTime, JournalModel> clipsByDay(
  Iterable<JournalModel> clips,
  DateTime from,
  DateTime to,
) {
  final start = _day(from), end = _day(to);
  final byDay = <DateTime, JournalModel>{};
  for (final e in clips) {
    if (!_liveClip(e)) continue;
    final d = _day(e.timestamp!);
    if (d.isBefore(start) || d.isAfter(end)) continue;
    final had = byDay[d];
    if (had == null || e.updatedAt.isAfter(had.updatedAt)) byDay[d] = e;
  }
  final days = byDay.keys.toList()..sort();
  return {for (final d in days) d: byDay[d]!};
}

/// `clip_2026-12-12_1a2b3c4d.mp4`.
String clipFileName(DateTime day, Random rng) {
  String two(int n) => n.toString().padLeft(2, '0');
  final hex = List.generate(8, (_) => rng.nextInt(16).toRadixString(16)).join();
  return 'clip_${day.year}-${two(day.month)}-${two(day.day)}_$hex.mp4';
}

/// How long a clip cut from a [sourceMs] video is: [clipSeconds] whole
/// seconds, or the whole seconds the video has when it's shorter. 0 when
/// the video is under a second (refused).
int clipLengthMs(int sourceMs, int clipSeconds) {
  final whole = sourceMs ~/ 1000;
  if (whole < 1) return 0;
  return min(clipSeconds, whole) * 1000;
}
