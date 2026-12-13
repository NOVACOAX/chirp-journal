import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/moods.dart';

/// Pure functions behind the mood analytics screen. Callers pass entries that
/// are already visible (e.g. not in the vault); each function still skips
/// deleted entries and entries without a timestamp. Days are local dates.

/// The average score for a run of days, or for one week or day in a trend.
/// Entries mood analytics may show: not deleted and nothing the vault
/// hides (opened vault entries count while the vault is open).
List<JournalModel> moodAnalyticsEntries(Iterable<JournalModel> entries) => [
  for (final e in entries)
    if (!e.hiddenByVault && !e.isDeleted) e,
];

class MoodPoint {
  const MoodPoint({
    required this.start,
    required this.average,
    required this.count,
  });

  /// Local midnight of the first day covered (a Monday for weekly points).
  final DateTime start;

  /// Mean of every scored entry covered.
  final double average;

  /// How many scored entries went into [average].
  final int count;
}

/// How many entries carry a feeling. `id == 'other'` is the folded remainder.
class FeelingCount {
  const FeelingCount(this.id, this.count);

  final String id;
  final int count;
}

enum MoodLinkKind { label, place }

/// A label or place and the average score of the entries that carry it.
class MoodLink {
  const MoodLink({
    required this.kind,
    required this.name,
    required this.average,
    required this.count,
  });

  final MoodLinkKind kind;
  final String name;
  final double average;
  final int count;
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime _nextDay(DateTime d) => DateTime(d.year, d.month, d.day + 1);

DateTime _nextWeek(DateTime d) => DateTime(d.year, d.month, d.day + 7);

DateTime _weekStart(DateTime d) =>
    DateTime(d.year, d.month, d.day - (d.weekday - 1));

/// Live entries dated within [from]..[to], both inclusive by day.
Iterable<JournalModel> _inRange(
  Iterable<JournalModel> entries,
  DateTime from,
  DateTime to,
) {
  final first = _day(from);
  final end = _nextDay(_day(to)); // exclusive
  return entries.where((e) {
    final at = e.timestamp;
    if (e.isDeleted || at == null) return false;
    return !at.isBefore(first) && at.isBefore(end);
  });
}

bool _scored(JournalModel e) => moodScore(e.mood) != null;

/// Average score per local day. Only days with at least one scored entry
/// appear; the key is local midnight.
Map<DateTime, double> dailyAverages(
  Iterable<JournalModel> entries,
  DateTime from,
  DateTime to,
) {
  final sums = <DateTime, int>{};
  final counts = <DateTime, int>{};
  for (final e in _inRange(entries, from, to).where(_scored)) {
    final day = _day(e.timestamp!.toLocal());
    sums[day] = (sums[day] ?? 0) + e.mood!;
    counts[day] = (counts[day] ?? 0) + 1;
  }
  return {for (final d in sums.keys) d: sums[d]! / counts[d]!};
}

/// [average] as a score from 1 to 5.
int? roundedScore(double average) => average.round().clamp(1, 5);

List<MoodPoint?> _trend(
  Iterable<JournalModel> entries,
  DateTime from,
  DateTime to,
  DateTime Function(DateTime) bucketStart,
  DateTime Function(DateTime) next,
) {
  final sums = <DateTime, int>{};
  final counts = <DateTime, int>{};
  for (final e in _inRange(entries, from, to).where(_scored)) {
    final key = bucketStart(e.timestamp!.toLocal());
    sums[key] = (sums[key] ?? 0) + e.mood!;
    counts[key] = (counts[key] ?? 0) + 1;
  }
  final last = _day(to);
  final result = <MoodPoint?>[];
  for (
    var start = bucketStart(from);
    !start.isAfter(last);
    start = next(start)
  ) {
    final count = counts[start];
    result.add(
      count == null
          ? null
          : MoodPoint(
              start: start,
              average: sums[start]! / count,
              count: count,
            ),
    );
  }
  return result;
}

/// One slot per Monday-starting week that overlaps [from]..[to]; null where
/// the week has no scored entry. The average is over entries, not days.
List<MoodPoint?> weeklyTrend(
  Iterable<JournalModel> entries,
  DateTime from,
  DateTime to,
) => _trend(entries, from, to, _weekStart, _nextWeek);

/// One slot per day in [from]..[to]; null where the day has no scored entry.
List<MoodPoint?> dailyTrend(
  Iterable<JournalModel> entries,
  DateTime from,
  DateTime to,
) => _trend(entries, from, to, _day, _nextDay);

/// Entries per feeling, most common first; ties go by the order feelings are
/// shown, then unknown ids by name. When more than [top] feelings appear the
/// rest are folded into one `other` item at the end.
List<FeelingCount> feelingCounts(
  Iterable<JournalModel> entries,
  DateTime from,
  DateTime to, {
  int top = 8,
}) {
  final counts = <String, int>{};
  for (final e in _inRange(entries, from, to)) {
    for (final id in e.feelings.toSet()) {
      counts[id] = (counts[id] ?? 0) + 1;
    }
  }
  int order(String id) {
    final i = feelings.indexWhere((f) => f.id == id);
    return i < 0 ? feelings.length : i;
  }

  final ids = counts.keys.toList()
    ..sort((a, b) {
      final byCount = counts[b]!.compareTo(counts[a]!);
      if (byCount != 0) return byCount;
      final byOrder = order(a).compareTo(order(b));
      return byOrder != 0 ? byOrder : a.compareTo(b);
    });
  final result = [for (final id in ids) FeelingCount(id, counts[id]!)];
  if (result.length <= top) return result;
  final rest = result.skip(top).fold<int>(0, (sum, c) => sum + c.count);
  return [...result.take(top), FeelingCount('other', rest)];
}

/// Labels and places whose scored entries sit well above or below the overall
/// average. A name needs at least [minCount] scored entries and an average at
/// least [minGap] away from the overall one. Strongest first.
({List<MoodLink> brighter, List<MoodLink> harder}) moodLinks(
  Iterable<JournalModel> entries,
  DateTime from,
  DateTime to, {
  double minGap = 0.5,
  int minCount = 3,
}) {
  final scored = _inRange(entries, from, to).where(_scored).toList();
  if (scored.isEmpty) return (brighter: <MoodLink>[], harder: <MoodLink>[]);
  final overall = scored.fold<int>(0, (s, e) => s + e.mood!) / scored.length;

  final sums = <(MoodLinkKind, String), int>{};
  final counts = <(MoodLinkKind, String), int>{};
  for (final e in scored) {
    final keys = <(MoodLinkKind, String)>{
      for (final l in e.labels ?? const <String>[])
        if (l.trim().isNotEmpty) (MoodLinkKind.label, l.trim()),
      if (e.address != null && e.address!.trim().isNotEmpty)
        (MoodLinkKind.place, e.address!.trim()),
    };
    for (final key in keys) {
      sums[key] = (sums[key] ?? 0) + e.mood!;
      counts[key] = (counts[key] ?? 0) + 1;
    }
  }
  final links = [
    for (final key in counts.keys)
      if (counts[key]! >= minCount)
        MoodLink(
          kind: key.$1,
          name: key.$2,
          average: sums[key]! / counts[key]!,
          count: counts[key]!,
        ),
  ];
  int byName(MoodLink a, MoodLink b) => a.name.compareTo(b.name);
  final brighter = links.where((l) => l.average >= overall + minGap).toList()
    ..sort((a, b) {
      final c = b.average.compareTo(a.average);
      if (c != 0) return c;
      final n = b.count.compareTo(a.count);
      return n != 0 ? n : byName(a, b);
    });
  final harder = links.where((l) => l.average <= overall - minGap).toList()
    ..sort((a, b) {
      final c = a.average.compareTo(b.average);
      if (c != 0) return c;
      final n = b.count.compareTo(a.count);
      return n != 0 ? n : byName(a, b);
    });
  return (brighter: brighter, harder: harder);
}
