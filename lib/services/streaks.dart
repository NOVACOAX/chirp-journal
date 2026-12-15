import 'dart:convert';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/tea_headings.dart';

/// The streak rule: which days count as written, and the walk over them
/// that gives the streak, freezes and repair. Pure Dart, so it can be tested
/// with plain lists. Days are local dates at midnight.

/// Entries created on or after this keep to the backfill limit (dated no
/// more than 2 days before they were made). Older ones count wherever they
/// are dated. Fixed in code so every phone agrees.
final DateTime streakRulesStart = DateTime(2026, 12, 12);

/// Ids older than this aren't read as creation times.
final DateTime _plausibleFrom = DateTime(2015);

/// How a day before today went.
enum StreakDay { written, frozen, missed }

/// Missed days that can still be filled to bring a streak back.
class RepairOffer {
  const RepairOffer({required this.days, required this.streakBefore});

  /// The missed days, oldest first.
  final List<DateTime> days;

  /// How long the streak was before the first missed day.
  final int streakBefore;
}

class StreakState {
  const StreakState({
    required this.current,
    required this.longest,
    required this.freezes,
    required this.writtenToday,
    required this.currentStart,
    required this.days,
    required this.repairable,
  });

  /// The streak through today, or through yesterday when today isn't
  /// written yet.
  final int current;

  /// The longest streak ever reached.
  final int longest;

  /// Freezes held now, 0 to 2.
  final int freezes;

  final bool writtenToday;

  /// The first day of the run [current] counts, frozen days included. Null
  /// when [current] is 0.
  final DateTime? currentStart;

  /// How each day from the first written day up to today went. Today is
  /// only here once written.
  final Map<DateTime, StreakDay> days;

  /// Set while a streak that ended can still be repaired.
  final RepairOffer? repairable;

  /// The streak ends unless something is written today.
  bool get atRisk => !writtenToday && current >= 1;

  static const empty = StreakState(
    current: 0,
    longest: 0,
    freezes: 0,
    writtenToday: false,
    currentStart: null,
    days: {},
    repairable: null,
  );
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime _addDays(DateTime d, int n) => DateTime(d.year, d.month, d.day + n);

/// When the entry with [id] was made, read as microseconds since epoch.
/// Null when that isn't plausible: not a whole number, before 2015 or more
/// than a day after [now].
DateTime? entryCreatedAt(String? id, DateTime now) {
  final micros = id == null ? null : int.tryParse(id);
  if (micros == null) return null;
  final latest = now.add(const Duration(days: 1)).microsecondsSinceEpoch;
  if (micros < _plausibleFrom.microsecondsSinceEpoch || micros > latest) {
    return null;
  }
  return DateTime.fromMicrosecondsSinceEpoch(micros);
}

/// The days of the update headings in the Quill delta [deltaJson], in the
/// order they appear. Empty when there are none or the json can't be read.
List<DateTime> teaUpdateDays(String? deltaJson) {
  if (deltaJson == null || deltaJson.isEmpty) return const [];
  Object? decoded;
  try {
    decoded = jsonDecode(deltaJson);
  } on FormatException {
    return const [];
  }
  final ops = decoded is Map ? decoded['ops'] : decoded;
  if (ops is! List) return const [];
  final text = StringBuffer();
  for (final op in ops) {
    if (op is Map && op['insert'] is String) text.write(op['insert']);
  }
  return [
    for (final line in text.toString().split('\n'))
      if (parseTeaUpdateHeading(line) case final at?) _day(at),
  ];
}

/// [day] as `yyyymmdd`, the way vault stubs keep tea update days.
int dayNumber(DateTime day) => day.year * 10000 + day.month * 100 + day.day;

/// The local day a [dayNumber] stands for.
DateTime dayFromNumber(int n) => DateTime(n ~/ 10000, n ~/ 100 % 100, n % 100);

/// Whether an entry dated [date] and made at [created] counts for its day:
/// made no earlier than that day and no later than the end of the second
/// day after it. Entries made before [streakRulesStart] always count.
bool _onTime(DateTime date, DateTime created) {
  if (created.isBefore(streakRulesStart)) return true;
  final day = _day(date);
  return !created.isBefore(day) && created.isBefore(_addDays(day, 3));
}

/// Every day something was written: a live entry dated that day and made on
/// time (see [streakRulesStart]), a rant let go that day ([letGoMillis],
/// milliseconds since epoch), or an update heading in a tea entry written
/// that day. Callers leave out drafts; vault entries count, and a vault
/// stub's update days come from its `updateDays`, so the streak is the
/// same locked and unlocked.
Set<DateTime> writtenDays(
  Iterable<JournalModel> entries,
  Iterable<int> letGoMillis,
  DateTime now,
) {
  final days = <DateTime>{};
  for (final entry in entries) {
    if (entry.isDeleted) continue;
    final created = entryCreatedAt(entry.id, now);
    final at = entry.timestamp?.toLocal();
    if (at != null && (created == null || _onTime(at, created))) {
      days.add(_day(at));
    }
    final updates = entry.isVaultStub
        ? entry.updateDays.map(dayFromNumber)
        : entry.isTea
        ? teaUpdateDays(entry.json)
        : const <DateTime>[];
    if (updates.isNotEmpty) {
      // * A heading is stamped as it is added, so one dated between the
      // * day the entry was made and its last change is on time.
      final first = created == null ? null : _day(created);
      final last = _day(entry.updatedAt.toLocal());
      for (final day in updates) {
        if (first != null && day.isBefore(first)) continue;
        if (day.isAfter(last)) continue;
        days.add(day);
      }
    }
  }
  for (final ms in letGoMillis) {
    days.add(_day(DateTime.fromMillisecondsSinceEpoch(ms)));
  }
  return days;
}

/// Walks from the first [written] day to today. A written day adds one to
/// the streak, and every 7th in a row earns a freeze (up to 2 held). A
/// missed day spends a freeze if one is held (the day is frozen: the streak
/// carries on but doesn't grow), otherwise it ends the streak. Today not
/// written yet changes nothing; the streak is at risk.
StreakState computeStreak(Set<DateTime> written, DateTime now) {
  final today = _day(now);
  final daysWritten = {
    for (final d in written)
      if (!_day(d).isAfter(today)) _day(d),
  };
  if (daysWritten.isEmpty) return StreakState.empty;
  final first = daysWritten.reduce((a, b) => a.isBefore(b) ? a : b);

  var streak = 0, run = 0, freezes = 0, longest = 0;
  DateTime? start;
  final marks = <DateTime, StreakDay>{};
  // * The latest gap that ended a streak, and the missed days in it so far.
  List<DateTime>? gapDays;
  var gapStreakBefore = 0;
  var inGap = false;

  for (var day = first; !day.isAfter(today); day = _addDays(day, 1)) {
    if (daysWritten.contains(day)) {
      if (streak == 0) start = day;
      streak++;
      run++;
      if (run % 7 == 0 && freezes < 2) freezes++;
      marks[day] = StreakDay.written;
      if (streak > longest) longest = streak;
      inGap = false;
    } else if (day == today) {
      // * Not written yet: the streak is at risk.
    } else if (streak > 0 && freezes > 0) {
      freezes--;
      run = 0;
      marks[day] = StreakDay.frozen;
    } else {
      if (streak > 0) {
        gapDays = [];
        gapStreakBefore = streak;
        inGap = true;
      }
      if (inGap) gapDays!.add(day);
      streak = 0;
      run = 0;
      start = null;
      marks[day] = StreakDay.missed;
    }
  }

  RepairOffer? repairable;
  if (gapDays != null &&
      gapStreakBefore >= 2 &&
      gapDays.every((d) => now.isBefore(_addDays(d, 3)))) {
    repairable = RepairOffer(
      days: List.unmodifiable(gapDays),
      streakBefore: gapStreakBefore,
    );
  }

  return StreakState(
    current: streak,
    longest: longest,
    freezes: freezes,
    writtenToday: daysWritten.contains(today),
    currentStart: start,
    days: Map.unmodifiable(marks),
    repairable: repairable,
  );
}

/// The streak to show today and on each day after, [days] in all, if
/// nothing more is written. The widgets look up their day in it, so they
/// stay right when the app isn't opened.
List<int> streakForecast(Set<DateTime> written, DateTime now, {int days = 8}) =>
    [
      for (var i = 0; i < days; i++)
        computeStreak(written, _addDays(now, i)).current,
    ];
