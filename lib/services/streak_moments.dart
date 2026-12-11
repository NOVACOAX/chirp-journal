import 'package:chirp_journal/services/streaks.dart';

/// Decides which full-screen streak moments are due. Pure Dart: it plans and
/// shows nothing. The caller shows the moments in order and keeps the
/// returned [MomentMemory].

/// Streak lengths that get a milestone moment: 3, 7, 14, 30, 50, 100, 200,
/// 365, then every further 100.
bool isMilestone(int n) {
  if (const {3, 7, 14, 30, 50, 100, 200, 365}.contains(n)) return true;
  return n > 365 && n % 100 == 0;
}

/// The kinds of moment, in the order they show.
enum MomentKind {
  freezeUsed,
  repairOffer,
  restored,
  aboutToEnd,
  milestone,
  badges,
}

class StreakMoment {
  const StreakMoment({
    required this.kind,
    this.count = 0,
    this.freezes = 0,
    this.day,
    this.days = const [],
    this.badgeIds = const [],
  });

  final MomentKind kind;

  /// The streak the moment is about: the current streak, the streak before a
  /// repairable gap, or the milestone reached. 0 for badges.
  final int count;

  /// Freezes held, for [MomentKind.aboutToEnd].
  final int freezes;

  /// The frozen day, the first missed day of an offer, or the day restored.
  final DateTime? day;

  /// Every day the moment is about, oldest first: the frozen days for
  /// [MomentKind.freezeUsed], the missed days still to fill for
  /// [MomentKind.repairOffer].
  final List<DateTime> days;

  /// The badges earned, for [MomentKind.badges].
  final List<String> badgeIds;
}

/// What this phone has already shown. Days are `yyyy-mm-dd`; a milestone is
/// `'<currentStart>@<n>'`.
class MomentMemory {
  MomentMemory({
    Set<String>? shownMilestones,
    Set<String>? announcedFrozen,
    this.lastRiskDay,
    Set<String>? repairOffered,
    this.pendingRepair,
    this.baselined = false,
  }) : shownMilestones = shownMilestones ?? <String>{},
       announcedFrozen = announcedFrozen ?? <String>{},
       repairOffered = repairOffered ?? <String>{};

  Set<String> shownMilestones;
  Set<String> announcedFrozen;
  String? lastRiskDay;
  Set<String> repairOffered;

  /// The first missed day of an offer made and not yet restored or expired.
  String? pendingRepair;

  /// Whether the first run has marked what already happened.
  bool baselined;

  MomentMemory copy() => MomentMemory(
    shownMilestones: {...shownMilestones},
    announcedFrozen: {...announcedFrozen},
    lastRiskDay: lastRiskDay,
    repairOffered: {...repairOffered},
    pendingRepair: pendingRepair,
    baselined: baselined,
  );

  Map<String, dynamic> toJson() => {
    'shownMilestones': shownMilestones.toList()..sort(),
    'announcedFrozen': announcedFrozen.toList()..sort(),
    'lastRiskDay': lastRiskDay,
    'repairOffered': repairOffered.toList()..sort(),
    'pendingRepair': pendingRepair,
    'baselined': baselined,
  };

  factory MomentMemory.fromJson(Map<String, dynamic> json) {
    Set<String> strings(Object? v) =>
        v is List ? {...v.whereType<String>()} : <String>{};
    return MomentMemory(
      shownMilestones: strings(json['shownMilestones']),
      announcedFrozen: strings(json['announcedFrozen']),
      lastRiskDay: json['lastRiskDay'] is String
          ? json['lastRiskDay'] as String
          : null,
      repairOffered: strings(json['repairOffered']),
      pendingRepair: json['pendingRepair'] is String
          ? json['pendingRepair'] as String
          : null,
      baselined: json['baselined'] == true,
    );
  }
}

String _key(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

DateTime _midnight(DateTime d) => DateTime(d.year, d.month, d.day);

DateTime? _parseKey(String key) {
  final p = key.split('-');
  if (p.length != 3) return null;
  final y = int.tryParse(p[0]), m = int.tryParse(p[1]), d = int.tryParse(p[2]);
  if (y == null || m == null || d == null) return null;
  return DateTime(y, m, d);
}

/// Every milestone up to and including [n], smallest first.
List<int> _milestonesUpTo(int n) => [
  for (final m in const [3, 7, 14, 30, 50, 100, 200, 365])
    if (m <= n) m,
  for (var m = 400; m <= n; m += 100) m,
];

/// Marks every milestone up to [state]'s current streak as shown in
/// [memory], for the streak's current run.
void markMilestonesShown(MomentMemory memory, StreakState state) {
  final start = state.currentStart;
  if (start == null) return;
  for (final m in _milestonesUpTo(state.current)) {
    memory.shownMilestones.add('${_key(start)}@$m');
  }
}

/// Works out the moments due now. [reached] is every badge the entries
/// reach and [earned] is every badge stored as earned; the difference comes
/// back as `newlyEarned` whether or not it is shown. Milestones and badges
/// only show when [celebrate] is true (writing on this phone just ended);
/// otherwise they are marked as shown without a screen. [memory] is left
/// untouched and the updated copy is returned.
({List<StreakMoment> moments, MomentMemory memory, Set<String> newlyEarned})
planMoments({
  required StreakState state,
  required MomentMemory memory,
  required Set<String> reached,
  required Set<String> earned,
  required DateTime now,
  required bool celebrate,
}) {
  final next = memory.copy();
  final newlyEarned = reached.difference(earned);
  final today = _midnight(now);
  final start = state.currentStart;

  void markMilestones() => markMilestonesShown(next, state);

  if (!next.baselined) {
    for (final e in state.days.entries) {
      if (e.value == StreakDay.frozen) next.announcedFrozen.add(_key(e.key));
    }
    markMilestones();
    next.baselined = true;
    return (moments: const [], memory: next, newlyEarned: newlyEarned);
  }

  final moments = <StreakMoment>[];

  // * Freeze used: frozen days in the last 7 days not announced yet. A
  // * frozen day before the current run belongs to a streak that has since
  // * broken, so it is marked announced without a moment.
  final frozen = [
    for (final e in state.days.entries)
      if (e.value == StreakDay.frozen &&
          !e.key.isBefore(DateTime(today.year, today.month, today.day - 7)) &&
          !next.announcedFrozen.contains(_key(e.key)))
        _midnight(e.key),
  ]..sort();
  for (final day in frozen) {
    next.announcedFrozen.add(_key(day));
    if (start == null || day.isBefore(_midnight(start))) continue;
    moments.add(
      StreakMoment(
        kind: MomentKind.freezeUsed,
        count: state.current,
        day: day,
        days: [day],
      ),
    );
  }

  // * Repair offer: once per first missed day.
  final offer = state.repairable;
  if (offer != null && offer.days.isNotEmpty) {
    final first = _midnight(offer.days.first);
    if (!next.repairOffered.contains(_key(first))) {
      next.repairOffered.add(_key(first));
      next.pendingRepair = _key(first);
      moments.add(
        StreakMoment(
          kind: MomentKind.repairOffer,
          count: offer.streakBefore,
          day: first,
          days: [for (final d in offer.days) _midnight(d)],
        ),
      );
    }
  }

  // * Restored: the offered day is written now. An offer that ran out
  // * without being filled just goes away. This must run after the repair
  // * offer block: when only the first of several missed days is filled, the
  // * offer now starts on the next day, and that block moves [pendingRepair]
  // * to it, so no false "restored" is shown.
  final pending = next.pendingRepair;
  if (pending != null) {
    final day = _parseKey(pending);
    final written = day != null && state.days[day] == StreakDay.written;
    if (written) {
      next.pendingRepair = null;
      moments.add(
        StreakMoment(kind: MomentKind.restored, count: state.current, day: day),
      );
    } else if (offer == null) {
      next.pendingRepair = null;
    }
  }

  // * About to end: first check of the day from 17:00.
  if (now.hour >= 17 &&
      !state.writtenToday &&
      state.current >= 2 &&
      next.lastRiskDay != _key(today)) {
    next.lastRiskDay = _key(today);
    moments.add(
      StreakMoment(
        kind: MomentKind.aboutToEnd,
        count: state.current,
        freezes: state.freezes,
      ),
    );
  }

  // * Milestone: the largest reached and not shown for this streak.
  if (start != null && (!celebrate || state.writtenToday)) {
    final reachedMilestones = _milestonesUpTo(state.current);
    if (celebrate &&
        reachedMilestones.isNotEmpty &&
        !next.shownMilestones.contains(
          '${_key(start)}@${reachedMilestones.last}',
        )) {
      moments.add(
        StreakMoment(kind: MomentKind.milestone, count: reachedMilestones.last),
      );
    }
    markMilestones();
  }

  if (celebrate && newlyEarned.isNotEmpty) {
    moments.add(
      StreakMoment(
        kind: MomentKind.badges,
        badgeIds: newlyEarned.toList()..sort(),
      ),
    );
  }

  return (moments: moments, memory: next, newlyEarned: newlyEarned);
}
