import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' show Rect;

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/clips.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/services/video_native.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/clips/movie_overlays.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart' show DateFormat;

/// The dates a movie covers.
enum MovieRange { thisMonth, lastMonth, thisYear, custom }

/// The movie's frame.
enum MovieShape {
  portrait(1080, 1920),
  landscape(1920, 1080);

  const MovieShape(this.width, this.height);
  final int width;
  final int height;
}

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// The first and last day of [r] around [now]. Custom uses [from] and [to]
/// (this month when either is missing).
({DateTime from, DateTime to}) movieDates(
  MovieRange r,
  DateTime now, {
  DateTime? from,
  DateTime? to,
}) {
  switch (r) {
    case MovieRange.lastMonth:
      return (
        from: DateTime(now.year, now.month - 1, 1),
        to: DateTime(now.year, now.month, 0),
      );
    case MovieRange.thisYear:
      return (from: DateTime(now.year, 1, 1), to: DateTime(now.year, 12, 31));
    case MovieRange.custom when from != null && to != null:
      final a = _day(from), b = _day(to);
      return a.isAfter(b) ? (from: b, to: a) : (from: a, to: b);
    case MovieRange.thisMonth:
    case MovieRange.custom:
      return (
        from: DateTime(now.year, now.month, 1),
        to: DateTime(now.year, now.month + 1, 0),
      );
  }
}

/// "December 2026", "2026", or "3 Dec – 9 Dec 2026" for the outro.
String movieRangeText(DateTime from, DateTime to) {
  final a = _day(from), b = _day(to);
  if (a.day == 1 && b == DateTime(a.year, a.month + 1, 0)) {
    return DateFormat('MMMM yyyy').format(a);
  }
  if (a == DateTime(a.year, 1, 1) && b == DateTime(a.year, 12, 31)) {
    return '${a.year}';
  }
  if (a == b) return DateFormat('d MMM yyyy').format(a);
  if (a.year == b.year) {
    return '${DateFormat('d MMM').format(a)} – ${DateFormat('d MMM yyyy').format(b)}';
  }
  final f = DateFormat('d MMM yyyy');
  return '${f.format(a)} – ${f.format(b)}';
}

/// The clips a movie will join, in date order.
class MoviePlan {
  const MoviePlan({
    required this.clips,
    required this.missing,
    required this.length,
  });

  final List<({DateTime day, String path})> clips;

  /// Days with a clip whose video isn't on this phone.
  final List<DateTime> missing;

  /// Every clip's own length plus the outro.
  final Duration length;

  /// The clips' seconds, without the outro.
  Duration get clipsLength => length - outroLength;
}

/// Plans a movie from [clips] between [from] and [to], files in [mediaDir].
MoviePlan moviePlan(
  Iterable<JournalModel> clips,
  DateTime from,
  DateTime to,
  String mediaDir,
  bool Function(String path) exists,
  int Function(String path) durationMs,
) {
  final found = <({DateTime day, String path})>[];
  final missing = <DateTime>[];
  var ms = 0;
  for (final MapEntry(key: day, value: clip) in clipsByDay(
    clips,
    from,
    to,
  ).entries) {
    final name = clip.videos?.firstOrNull;
    final path = name == null ? null : '$mediaDir/$name';
    if (path == null || !exists(path)) {
      missing.add(day);
      continue;
    }
    found.add((day: day, path: path));
    ms += durationMs(path);
  }
  return MoviePlan(
    clips: found,
    missing: missing,
    length: Duration(milliseconds: ms) + outroLength,
  );
}

/// Where a movie's clips come from; tests swap every part.
class MovieSources {
  MovieSources({
    required this.clips,
    required this.mediaDir,
    required this.exists,
    required this.durationMs,
    required this.syncOn,
    required this.syncNow,
    required this.settled,
  });

  /// The app's clips, files and sync.
  factory MovieSources.app() => MovieSources(
    clips: () => clipEntriesList,
    mediaDir: () => '${appData.value.directory}/media/videos',
    exists: (p) => File(p).existsSync(),
    durationMs: VideoNative.durationMs,
    syncOn: () =>
        Get.isRegistered<SyncService>() && SyncService.instance.enabled,
    syncNow: () => SyncService.instance.syncNow(),
    settled: (t) => SyncService.instance.settled(timeout: t),
  );

  final Iterable<JournalModel> Function() clips;
  final String Function() mediaDir;
  final bool Function(String path) exists;
  final Future<int> Function(String path) durationMs;
  final bool Function() syncOn;
  final Future<void> Function() syncNow;
  final Future<void> Function(Duration timeout) settled;

  /// Each file's length, looked up once.
  final _lengths = <String, int>{};
}

Future<MoviePlan> _plan(MovieSources s, DateTime from, DateTime to) async {
  final dir = s.mediaDir();
  final clips = s.clips().toList();
  // * Look up each file's length once, then plan with the answers.
  for (final clip in clipsByDay(clips, from, to).values) {
    final name = clip.videos?.firstOrNull;
    if (name == null) continue;
    final path = '$dir/$name';
    if (s._lengths.containsKey(path) || !s.exists(path)) continue;
    try {
      s._lengths[path] = await s.durationMs(path);
    } catch (_) {
      s._lengths[path] = 0;
    }
  }
  return moviePlan(clips, from, to, dir, s.exists, (p) => s._lengths[p] ?? 0);
}

/// Plans the movie. When clips are missing and sync is on, runs a sync
/// first (up to 60 s) and plans again, so only clips still missing after
/// that are skipped.
Future<MoviePlan> planWithFetch(
  DateTime from,
  DateTime to, {
  MovieSources? sources,
  void Function(int missing)? onFetching,
}) async {
  final s = sources ?? MovieSources.app();
  final first = await _plan(s, from, to);
  if (first.missing.isEmpty || !s.syncOn()) return first;
  onFetching?.call(first.missing.length);
  try {
    await s.syncNow();
    await s.settled(const Duration(seconds: 60));
  } catch (_) {
    // * Sync failing leaves the plan as it was.
  }
  return _plan(s, from, to);
}

/// The gain that brings a clip to an even level: −20 dBFS RMS, kept
/// between −20 and +12 dB, never pushing the peak over −1 dBFS. Clips
/// quieter than −50 dBFS RMS (near silence) aren't boosted.
double clipGainDb({required double rmsDb, required double peakDb}) {
  if (rmsDb < -50) return 0;
  var gain = (-20 - rmsDb).clamp(-20.0, 12.0);
  gain = math.min(gain, -1 - peakDb);
  return gain.clamp(-20.0, 12.0).toDouble();
}

/// Where a [srcW] × [srcH] picture sits when fitted into a [w] × [h] frame
/// with black bars.
Rect fittedPicture(num srcW, num srcH, num w, num h) {
  if (srcW <= 0 || srcH <= 0) {
    return Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble());
  }
  final scale = math.min(w / srcW, h / srcH);
  final pw = srcW * scale, ph = srcH * scale;
  return Rect.fromLTWH(
    (w - pw) / 2,
    (h - ph) / 2,
    pw.toDouble(),
    ph.toDouble(),
  );
}
