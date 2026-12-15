import 'dart:convert';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/streaks.dart';
import 'package:chirp_journal/services/vault/vault_stub.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime(2026, 12, 20, 12);

/// An entry dated [ts] whose id says it was made at [made] (or [ts]).
JournalModel e(
  DateTime ts, {
  DateTime? made,
  String? kind,
  String? json,
  int privacy = 0,
}) => JournalModel(
  id: (made ?? ts).microsecondsSinceEpoch.toString(),
  timestamp: ts,
  kind: kind,
  json: json,
  privacyLevel: privacy,
);

DateTime d(int day, [int month = 12]) => DateTime(2026, month, day);

/// Every day from [from] to [to], both inclusive.
Set<DateTime> run(DateTime from, DateTime to) => {
  for (
    var day = from;
    !day.isAfter(to);
    day = DateTime(day.year, day.month, day.day + 1)
  )
    day,
};

String delta(List<String> lines) => jsonEncode([
  for (final line in lines) ...[
    {'insert': line},
    {
      'insert': '\n',
      if (line.startsWith('Update')) 'attributes': {'header': 3},
    },
  ],
]);

void main() {
  group('entryCreatedAt', () {
    test('reads the id as microseconds since epoch', () {
      final at = entryCreatedAt('1796940406000000', now);
      expect(at, isNotNull);
      expect(at!.year, 2026);
    });

    test('null when not plausible', () {
      expect(entryCreatedAt('abc', now), isNull);
      expect(entryCreatedAt('1', now), isNull);
      expect(entryCreatedAt(null, now), isNull);
      final later = DateTime(2026, 12, 22).microsecondsSinceEpoch.toString();
      expect(entryCreatedAt(later, now), isNull);
    });
  });

  group('teaUpdateDays', () {
    test('dates of update headings, with or without a time', () {
      final json = delta([
        'The start',
        'Update · 18 Dec 2026',
        'more',
        'Update · 19 Dec 2026, 14:05',
        'Update · 19 Xyz 2026',
      ]);
      expect(teaUpdateDays(json), [d(18), d(19)]);
    });

    test('empty for null or broken json', () {
      expect(teaUpdateDays(null), isEmpty);
      expect(teaUpdateDays('not json'), isEmpty);
    });
  });

  group('writtenDays', () {
    Set<DateTime> days(
      List<JournalModel> entries, [
      List<int> letGo = const [],
    ]) => writtenDays(entries, letGo, now);

    test('an entry made the same day counts', () {
      expect(days([e(DateTime(2026, 12, 15, 9))]), {d(15)});
    });

    test('dated Monday made Wednesday counts, made Thursday does not', () {
      final mon = DateTime(2026, 12, 14, 9);
      expect(days([e(mon, made: DateTime(2026, 12, 16, 23, 59))]), {d(14)});
      expect(days([e(mon, made: DateTime(2026, 12, 17, 0, 1))]), isEmpty);
    });

    test('dated tomorrow made today does not count', () {
      expect(days([e(DateTime(2026, 12, 21, 9), made: now)]), isEmpty);
    });

    test('dated today made yesterday does not count', () {
      expect(
        days([e(DateTime(2026, 12, 20, 9), made: DateTime(2026, 12, 19, 20))]),
        isEmpty,
      );
    });

    test('made before streakRulesStart counts whatever the gap', () {
      expect(
        days([e(DateTime(2026, 3, 1, 9), made: DateTime(2026, 12, 11, 9))]),
        {d(1, 3)},
      );
    });

    test('an id that is not a time counts', () {
      final entry = JournalModel(id: 'dayone-42', timestamp: d(2, 3));
      expect(days([entry]), {d(2, 3)});
    });

    test('a private entry counts', () {
      expect(days([e(DateTime(2026, 12, 15, 9), privacy: 1)]), {d(15)});
    });

    test('deleted entries do not count', () {
      final entry = e(DateTime(2026, 12, 15, 9))..markDeleted(now);
      expect(days([entry]), isEmpty);
    });

    test('a let-go time counts its day', () {
      expect(days([], [DateTime(2026, 12, 17, 22).millisecondsSinceEpoch]), {
        d(17),
      });
    });

    test('a tea update counts when between made and last updated', () {
      final json = delta(['Gossip', 'Update · 18 Dec 2026']);
      JournalModel tea({required DateTime updated}) =>
          e(DateTime(2026, 12, 15, 9), kind: 'tea', json: json)
            ..updatedAt = updated;

      expect(days([tea(updated: DateTime(2026, 12, 18, 10))]), {d(15), d(18)});
      expect(days([tea(updated: DateTime(2026, 12, 17, 10))]), {d(15)});

      final early = e(DateTime(2026, 12, 19, 9), kind: 'tea', json: json)
        ..updatedAt = DateTime(2026, 12, 20, 9);
      expect(days([early]), {d(19)});
    });

    test('a tea entry and its stub give the same written days', () {
      final json = delta(['Gossip', 'Update · 18 Dec 2026']);
      final tea = e(DateTime(2026, 12, 15, 9), kind: 'tea', json: json)
        ..updatedAt = DateTime(2026, 12, 19, 10);
      final stub = makeStub(tea, 'v:x', const {}, DateTime(2026, 12, 19, 10));
      expect(days([stub]), days([tea]));
      expect(days([stub]), {d(15), d(18)});
    });

    test('a stub follows the tea on-time rule for its update days', () {
      final stub = JournalModel(
        id: DateTime(2026, 12, 15, 9).microsecondsSinceEpoch.toString(),
        timestamp: DateTime(2026, 12, 15, 9),
        privacyLevel: 2,
        sealed: 'v:x',
        updatedAt: DateTime(2026, 12, 17, 10),
        // Before it was made, on time, after its last change.
        updateDays: [20261214, 20261216, 20261218],
      );
      expect(days([stub]), {d(15), d(16)});
    });

    test('a locked rant stub still counts its day', () {
      final rant = e(DateTime(2026, 12, 15, 9), kind: 'rant', privacy: 2);
      final stub = makeStub(rant, 'v:x', const {}, DateTime(2026, 12, 15, 10));
      expect(days([stub]), {d(15)});
    });

    test('update headings outside tea entries do not count', () {
      final json = delta(['Update · 18 Dec 2026']);
      final entry = e(DateTime(2026, 12, 15, 9), json: json)
        ..updatedAt = DateTime(2026, 12, 19);
      expect(days([entry]), {d(15)});
    });
  });

  group('computeStreak', () {
    test('5 days through today', () {
      final s = computeStreak(run(d(16), d(20)), now);
      expect(s.current, 5);
      expect(s.longest, 5);
      expect(s.writtenToday, isTrue);
      expect(s.atRisk, isFalse);
      expect(s.currentStart, d(16));
      expect(s.days[d(16)], StreakDay.written);
    });

    test('through yesterday only is at risk', () {
      final s = computeStreak(run(d(16), d(19)), now);
      expect(s.current, 4);
      expect(s.writtenToday, isFalse);
      expect(s.atRisk, isTrue);
      expect(s.days.containsKey(d(20)), isFalse);
    });

    test('7 in a row earns a freeze', () {
      expect(computeStreak(run(d(14), d(20)), now).freezes, 1);
      expect(computeStreak(run(d(15), d(20)), now).freezes, 0);
    });

    test('21 in a row holds at most 2 freezes', () {
      expect(computeStreak(run(d(30, 11), d(20)), now).freezes, 2);
    });

    test('a gap after 7 written days is frozen', () {
      final s = computeStreak(run(d(12), d(18)), now);
      expect(s.days[d(19)], StreakDay.frozen);
      expect(s.current, 7);
      expect(s.freezes, 0);
      expect(s.currentStart, d(12));
      expect(s.atRisk, isTrue);
      expect(s.repairable, isNull);
    });

    test('the next freeze needs 7 more written days after a frozen one', () {
      // * 1–10 earns a freeze on the 7th, 11 spends it. Without the reset,
      // * run would reach 14 on the 15th and earn another.
      final four = computeStreak({
        ...run(d(1), d(10)),
        ...run(d(12), d(15)),
      }, DateTime(2026, 12, 15, 20));
      expect(four.days[d(11)], StreakDay.frozen);
      expect(four.freezes, 0);
      final seven = computeStreak({
        ...run(d(1), d(10)),
        ...run(d(12), d(18)),
      }, DateTime(2026, 12, 18, 20));
      expect(seven.freezes, 1);
      expect(seven.current, 17);
      expect(seven.currentStart, d(1));
    });

    test('a gap with no freeze ends the streak; longest keeps the old run', () {
      final s = computeStreak({...run(d(1), d(5)), ...run(d(18), d(20))}, now);
      expect(s.current, 3);
      expect(s.longest, 5);
      expect(s.currentStart, d(18));
      expect(s.days[d(6)], StreakDay.missed);
      expect(s.days[d(17)], StreakDay.missed);
    });

    test('empty set is StreakState.empty', () {
      expect(computeStreak({}, now), same(StreakState.empty));
      expect(StreakState.empty.current, 0);
      expect(StreakState.empty.atRisk, isFalse);
    });

    test('days after today are ignored', () {
      final s = computeStreak({d(22)}, now);
      expect(s.current, 0);
      expect(s.days, isEmpty);
    });

    test('crosses month boundaries', () {
      final s = computeStreak(run(d(30, 11), d(2)), DateTime(2026, 12, 2, 18));
      expect(s.current, 3);
      expect(s.currentStart, d(30, 11));
      expect(s.days.keys, [d(30, 11), d(1), d(2)]);
    });
  });

  group('repair', () {
    // * 9–15 earns a freeze, 16 spends it, 17 is written: streak 8, no
    // * freeze left, then 18 and 19 are missed.
    final history = {...run(d(9), d(15)), d(17)};

    test('missed days still in their window are repairable', () {
      final s = computeStreak(history, now);
      expect(s.current, 0);
      expect(s.repairable, isNotNull);
      expect(s.repairable!.days, [d(18), d(19)]);
      expect(s.repairable!.streakBefore, 8);
    });

    test('not repairable once the first missed day is out of its window', () {
      expect(
        computeStreak(history, DateTime(2026, 12, 21, 0, 1)).repairable,
        isNull,
      );
    });

    test('a streak of 1 before the gap is not repairable', () {
      expect(computeStreak({d(17)}, now).repairable, isNull);
    });

    test('a repaired day joins the run', () {
      final s = computeStreak({...history, d(18), d(19)}, now);
      expect(s.current, 10);
      expect(s.days[d(16)], StreakDay.frozen);
      expect(s.repairable, isNull);
    });

    test('repairing a frozen day gives the freeze back', () {
      final before = run(d(11), d(17));
      final now = DateTime(2026, 12, 19, 12);
      final frozen = computeStreak(before, now);
      expect(frozen.days[d(18)], StreakDay.frozen);
      expect(frozen.freezes, 0);

      final repaired = computeStreak({...before, d(18)}, now);
      expect(repaired.days[d(18)], StreakDay.written);
      expect(repaired.freezes, 1);
    });
  });

  group('clips', () {
    JournalModel clip(DateTime day, {required DateTime made}) => JournalModel(
      id: made.microsecondsSinceEpoch.toString(),
      timestamp: DateTime(day.year, day.month, day.day, 12),
      videos: ['clip_x.mp4'],
      kind: 'clip',
    );

    test('clip counts as written day', () {
      final days = writtenDays(
        [clip(d(19), made: DateTime(2026, 12, 19, 20))],
        [],
        now,
      );
      expect(days, contains(d(19)));
    });

    test('late clip within 2 days repairs', () {
      final days = writtenDays(
        [clip(d(18), made: DateTime(2026, 12, 20, 9))],
        [],
        now,
      );
      expect(days, contains(d(18)));
    });

    test('clip made 4 days late does not count', () {
      final days = writtenDays(
        [clip(d(16), made: DateTime(2026, 12, 20, 9))],
        [],
        now,
      );
      expect(days, isNot(contains(d(16))));
    });
  });

  group('streakForecast', () {
    Set<DateTime> days(int from, int to) => {
      for (var d = from; d <= to; d++) DateTime(2026, 11, d),
    };
    final now = DateTime(2026, 11, 15, 21);

    test('without a freeze the streak ends the day after a missed one', () {
      expect(streakForecast(days(13, 14), now, days: 4), [2, 0, 0, 0]);
      expect(streakForecast(days(13, 15), now, days: 4), [3, 3, 0, 0]);
    });

    test('a freeze holds it one day longer', () {
      // * 7 days in a row earned one freeze.
      expect(streakForecast(days(8, 14), now, days: 4), [7, 7, 0, 0]);
      expect(streakForecast(days(9, 15), now, days: 4), [7, 7, 7, 0]);
    });

    test('nothing written is 0 throughout', () {
      expect(streakForecast({}, now, days: 3), [0, 0, 0]);
    });
  });
}
