import 'dart:convert';

import 'package:chirp_journal/services/streak_moments.dart';
import 'package:chirp_journal/services/streaks.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime(y, m, day);

StreakState state({
  int current = 0,
  int freezes = 0,
  bool writtenToday = false,
  DateTime? currentStart,
  Map<DateTime, StreakDay> days = const {},
  RepairOffer? repairable,
}) => StreakState(
  current: current,
  longest: current,
  freezes: freezes,
  writtenToday: writtenToday,
  currentStart: currentStart,
  days: days,
  repairable: repairable,
);

MomentMemory baselined() => MomentMemory(baselined: true);

final noon = DateTime(2027, 3, 10, 12);
final evening = DateTime(2027, 3, 10, 18);

({List<StreakMoment> moments, MomentMemory memory, Set<String> newlyEarned})
plan(
  StreakState s,
  MomentMemory m, {
  DateTime? now,
  bool celebrate = true,
  Set<String> reached = const {},
  Set<String> earned = const {},
}) => planMoments(
  state: s,
  memory: m,
  reached: reached,
  earned: earned,
  now: now ?? noon,
  celebrate: celebrate,
);

void main() {
  test('isMilestone', () {
    for (final n in [3, 7, 14, 30, 50, 100, 200, 365, 400, 500, 1000]) {
      expect(isMilestone(n), isTrue, reason: '$n');
    }
    for (final n in [0, 1, 2, 4, 8, 366, 450, 399, 401]) {
      expect(isMilestone(n), isFalse, reason: '$n');
    }
  });

  test('MomentKind order is the show order', () {
    expect(MomentKind.values, [
      MomentKind.freezeUsed,
      MomentKind.repairOffer,
      MomentKind.restored,
      MomentKind.aboutToEnd,
      MomentKind.milestone,
      MomentKind.badges,
    ]);
  });

  test('baseline run marks everything and shows nothing', () {
    final s = state(
      current: 8,
      writtenToday: true,
      currentStart: d(2027, 3, 3),
      days: {d(2027, 3, 5): StreakDay.frozen, d(2027, 3, 9): StreakDay.written},
      repairable: RepairOffer(days: [d(2027, 3, 1)], streakBefore: 4),
    );
    final r = plan(
      s,
      MomentMemory(),
      reached: {'entries-1', 'entries-10'},
      earned: {'entries-1'},
    );
    expect(r.moments, isEmpty);
    expect(r.newlyEarned, {'entries-10'});
    expect(r.memory.baselined, isTrue);
    expect(r.memory.announcedFrozen, {'2027-03-05'});
    expect(r.memory.shownMilestones, {'2027-03-03@3', '2027-03-03@7'});
    // * Nothing left to show on the next run.
    final again = plan(s, r.memory, now: evening);
    expect(again.moments.map((m) => m.kind), [MomentKind.repairOffer]);
  });

  test('freezeUsed fires once per frozen day within the last 7 days', () {
    final s = state(
      current: 5,
      currentStart: d(2027, 3, 1),
      days: {
        d(2027, 3, 9): StreakDay.frozen,
        d(2027, 3, 8): StreakDay.frozen,
        d(2027, 2, 20): StreakDay.frozen,
        d(2027, 3, 7): StreakDay.written,
      },
    );
    final r = plan(s, baselined());
    expect(r.moments.map((m) => m.kind), [
      MomentKind.freezeUsed,
      MomentKind.freezeUsed,
    ]);
    expect(r.moments.map((m) => m.day), [d(2027, 3, 8), d(2027, 3, 9)]);
    expect(r.moments.map((m) => m.days), [
      [d(2027, 3, 8)],
      [d(2027, 3, 9)],
    ]);
    expect(r.moments.first.count, 5);
    expect(r.memory.announcedFrozen, {'2027-03-08', '2027-03-09'});
    expect(plan(s, r.memory).moments, isEmpty);
  });

  test('repair offer, then restored once the day is written', () {
    final offer = RepairOffer(
      days: [d(2027, 3, 8), d(2027, 3, 9)],
      streakBefore: 6,
    );
    final broken = state(repairable: offer);
    final r1 = plan(broken, baselined());
    expect(r1.moments, hasLength(1));
    final m = r1.moments.single;
    expect(m.kind, MomentKind.repairOffer);
    expect(m.day, d(2027, 3, 8));
    expect(m.days, [d(2027, 3, 8), d(2027, 3, 9)]);
    expect(m.count, 6);
    expect(r1.memory.repairOffered, {'2027-03-08'});
    expect(r1.memory.pendingRepair, '2027-03-08');

    // * Offered once: asking again shows nothing and keeps it pending.
    final r2 = plan(broken, r1.memory);
    expect(r2.moments, isEmpty);
    expect(r2.memory.pendingRepair, '2027-03-08');

    final fixed = state(
      current: 7,
      writtenToday: false,
      currentStart: d(2027, 3, 2),
      days: {d(2027, 3, 8): StreakDay.written},
    );
    final r3 = plan(fixed, r2.memory);
    expect(r3.moments.map((m) => m.kind), [MomentKind.restored]);
    expect(r3.moments.single.day, d(2027, 3, 8));
    expect(r3.moments.single.count, 7);
    expect(r3.memory.pendingRepair, isNull);
    expect(plan(fixed, r3.memory).moments, isEmpty);
  });

  test('an expired offer clears silently', () {
    final memory = MomentMemory(
      baselined: true,
      repairOffered: {'2027-03-08'},
      pendingRepair: '2027-03-08',
    );
    final r = plan(state(days: {d(2027, 3, 8): StreakDay.missed}), memory);
    expect(r.moments, isEmpty);
    expect(r.memory.pendingRepair, isNull);
    expect(r.memory.repairOffered, {'2027-03-08'});
  });

  test('aboutToEnd: 16:59 no, 17:00 yes, then not again that day', () {
    final s = state(current: 4, freezes: 1, currentStart: d(2027, 3, 7));
    final early = plan(s, baselined(), now: DateTime(2027, 3, 10, 16, 59));
    expect(early.moments, isEmpty);
    expect(early.memory.lastRiskDay, isNull);

    final at5 = plan(s, early.memory, now: DateTime(2027, 3, 10, 17));
    expect(at5.moments, hasLength(1));
    expect(at5.moments.single.kind, MomentKind.aboutToEnd);
    expect(at5.moments.single.count, 4);
    expect(at5.moments.single.freezes, 1);
    expect(at5.memory.lastRiskDay, '2027-03-10');

    final later = plan(s, at5.memory, now: DateTime(2027, 3, 10, 21));
    expect(later.moments, isEmpty);
    final nextDay = plan(s, at5.memory, now: DateTime(2027, 3, 11, 17, 30));
    expect(nextDay.moments, hasLength(1));
  });

  test('aboutToEnd needs current >= 2 and nothing written today', () {
    expect(plan(state(current: 1), baselined(), now: evening).moments, isEmpty);
    expect(
      plan(
        state(current: 5, writtenToday: true, currentStart: d(2027, 3, 6)),
        baselined(),
        now: evening,
        celebrate: false,
      ).moments,
      isEmpty,
    );
  });

  test('milestone fires once per streak, largest reached only', () {
    final s = state(
      current: 7,
      writtenToday: true,
      currentStart: d(2027, 3, 4),
    );
    final r = plan(s, baselined());
    expect(r.moments, hasLength(1));
    expect(r.moments.single.kind, MomentKind.milestone);
    expect(r.moments.single.count, 7);
    expect(r.memory.shownMilestones, {'2027-03-04@3', '2027-03-04@7'});
    expect(plan(s, r.memory).moments, isEmpty);

    // * A new streak start earns the same milestone again.
    final next = state(
      current: 3,
      writtenToday: true,
      currentStart: d(2027, 3, 8),
    );
    expect(plan(next, r.memory).moments.single.count, 3);
  });

  test('milestone waits for writtenToday', () {
    final s = state(current: 7, currentStart: d(2027, 3, 3));
    final r = plan(s, baselined());
    expect(r.moments, isEmpty);
    expect(r.memory.shownMilestones, isEmpty);
  });

  test('celebrate false: no milestone or badges moments, still earned', () {
    final s = state(
      current: 7,
      writtenToday: true,
      currentStart: d(2027, 3, 4),
    );
    final r = plan(
      s,
      baselined(),
      celebrate: false,
      reached: {'a', 'b'},
      earned: {'a'},
    );
    expect(r.moments, isEmpty);
    expect(r.newlyEarned, {'b'});
    expect(r.memory.shownMilestones, {'2027-03-04@3', '2027-03-04@7'});
    // * Celebrating later doesn't bring the old milestone back.
    expect(plan(s, r.memory).moments, isEmpty);
  });

  test('badges moment lists the newly earned ids', () {
    final r = plan(
      state(),
      baselined(),
      reached: {'entries-1', 'entries-10', 'old'},
      earned: {'old'},
    );
    expect(r.moments, hasLength(1));
    expect(r.moments.single.kind, MomentKind.badges);
    expect(r.moments.single.badgeIds, ['entries-1', 'entries-10']);
    expect(r.newlyEarned, {'entries-1', 'entries-10'});
    expect(
      plan(state(), baselined(), reached: {'old'}, earned: {'old'}).moments,
      isEmpty,
    );
  });

  test('several moments follow MomentKind order', () {
    final s = state(
      current: 3,
      writtenToday: true,
      currentStart: d(2027, 3, 8),
      days: {d(2027, 3, 9): StreakDay.frozen},
    );
    final memory = MomentMemory(
      baselined: true,
      pendingRepair: '2027-03-01',
      repairOffered: {'2027-03-01'},
    );
    final withRestore = plan(
      StreakState(
        current: 3,
        longest: 3,
        freezes: 0,
        writtenToday: true,
        currentStart: d(2027, 3, 8),
        days: {
          d(2027, 3, 9): StreakDay.frozen,
          d(2027, 3, 1): StreakDay.written,
        },
        repairable: null,
      ),
      memory,
      reached: {'x'},
    );
    expect(withRestore.moments.map((m) => m.kind), [
      MomentKind.freezeUsed,
      MomentKind.restored,
      MomentKind.milestone,
      MomentKind.badges,
    ]);
    // * Without a restore the rest keep their order.
    final r = plan(s, baselined(), reached: {'x'});
    expect(r.moments.map((m) => m.kind), [
      MomentKind.freezeUsed,
      MomentKind.milestone,
      MomentKind.badges,
    ]);
  });

  test('a repair offer shows before about to end', () {
    final s = state(
      current: 2,
      currentStart: d(2027, 3, 9),
      repairable: RepairOffer(days: [d(2027, 3, 1)], streakBefore: 3),
    );
    final r = plan(s, baselined(), now: evening);
    expect(r.moments.map((m) => m.kind), [
      MomentKind.repairOffer,
      MomentKind.aboutToEnd,
    ]);
  });

  test('planMoments does not mutate the memory it is given', () {
    final memory = baselined();
    final s = state(
      current: 3,
      writtenToday: true,
      currentStart: d(2027, 3, 8),
      days: {d(2027, 3, 9): StreakDay.frozen},
    );
    final r = plan(s, memory, now: evening);
    expect(r.memory, isNot(same(memory)));
    expect(memory.shownMilestones, isEmpty);
    expect(memory.announcedFrozen, isEmpty);
    expect(memory.lastRiskDay, isNull);
  });

  test('a freeze that did not save the streak is not celebrated', () {
    // * Mon frozen, Tue missed, first check on Wed.
    final s = state(
      current: 0,
      days: {d(2027, 3, 8): StreakDay.frozen, d(2027, 3, 9): StreakDay.missed},
      repairable: RepairOffer(days: [d(2027, 3, 9)], streakBefore: 5),
    );
    final r = plan(s, baselined());
    expect(r.moments.map((m) => m.kind), [MomentKind.repairOffer]);
    expect(r.memory.announcedFrozen, {'2027-03-08'});
  });

  test('filling only the first of two missed days is not restored', () {
    final both = state(
      repairable: RepairOffer(
        days: [d(2027, 3, 8), d(2027, 3, 9)],
        streakBefore: 6,
      ),
    );
    final r1 = plan(both, baselined());
    final partly = state(
      current: 1,
      currentStart: d(2027, 3, 8),
      days: {d(2027, 3, 8): StreakDay.written, d(2027, 3, 9): StreakDay.missed},
      repairable: RepairOffer(days: [d(2027, 3, 9)], streakBefore: 7),
    );
    final r2 = plan(partly, r1.memory);
    expect(r2.moments.map((m) => m.kind), [MomentKind.repairOffer]);
    expect(r2.moments.single.day, d(2027, 3, 9));
    expect(r2.memory.pendingRepair, '2027-03-09');
  });

  test('memory JSON round-trips through plain JSON', () {
    final memory = MomentMemory(
      shownMilestones: {'2027-03-01@3'},
      announcedFrozen: {'2027-03-02'},
      lastRiskDay: '2027-03-05',
      repairOffered: {'2027-03-04'},
      pendingRepair: '2027-03-04',
      baselined: true,
    );
    final back = MomentMemory.fromJson(
      jsonDecode(jsonEncode(memory.toJson())) as Map<String, dynamic>,
    );
    expect(back.shownMilestones, memory.shownMilestones);
    expect(back.announcedFrozen, memory.announcedFrozen);
    expect(back.lastRiskDay, '2027-03-05');
    expect(back.repairOffered, memory.repairOffered);
    expect(back.pendingRepair, '2027-03-04');
    expect(back.baselined, isTrue);
  });

  test('fromJson tolerates missing keys', () {
    final m = MomentMemory.fromJson(const {});
    expect(m.baselined, isFalse);
    expect(m.shownMilestones, isEmpty);
    expect(m.announcedFrozen, isEmpty);
    expect(m.repairOffered, isEmpty);
    expect(m.lastRiskDay, isNull);
    expect(m.pendingRepair, isNull);
  });
}
