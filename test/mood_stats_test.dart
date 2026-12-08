import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/mood_stats.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:flutter_test/flutter_test.dart';

int _n = 0;

JournalModel entry(
  DateTime at, {
  int? mood,
  List<String> feelings = const [],
  List<String>? labels,
  String? address,
  bool deleted = false,
}) {
  final e = JournalModel(
    id: 'e${_n++}',
    timestamp: at,
    mood: mood,
    feelings: feelings,
    labels: labels,
    address: address,
  );
  if (deleted) e.markDeleted(DateTime(2026, 12, 20));
  return e;
}

void main() {
  final from = DateTime(2026, 12, 1);
  final to = DateTime(2026, 12, 31);

  test('dailyAverages averages a day\'s scored entries and skips unscored', () {
    final result = dailyAverages(
      [
        entry(DateTime(2026, 12, 3, 9), mood: 2),
        entry(DateTime(2026, 12, 3, 21), mood: 5),
        entry(DateTime(2026, 12, 4, 9), feelings: ['calm']),
        entry(DateTime(2026, 12, 5, 9)),
      ],
      from,
      to,
    );
    expect(result, {DateTime(2026, 12, 3): 3.5});
  });

  test(
    'dailyAverages leaves out deleted entries and those outside the range',
    () {
      final noTimestamp = JournalModel(id: 'x', mood: 5);
      final result = dailyAverages(
        [
          entry(DateTime(2026, 12, 3, 9), mood: 4),
          entry(DateTime(2026, 12, 3, 10), mood: 1, deleted: true),
          entry(DateTime(2026, 11, 30, 23), mood: 5),
          entry(DateTime(2027, 1, 1, 0, 30), mood: 5),
          entry(DateTime(2026, 12, 1, 0, 5), mood: 2),
          entry(DateTime(2026, 12, 31, 23, 55), mood: 3),
          noTimestamp,
        ],
        from,
        to,
      );
      expect(result, {
        DateTime(2026, 12, 1): 2.0,
        DateTime(2026, 12, 3): 4.0,
        DateTime(2026, 12, 31): 3.0,
      });
    },
  );

  test('roundedScore rounds and clamps', () {
    expect(roundedScore(3.5), 4);
    expect(roundedScore(2.49), 2);
    expect(roundedScore(0.2), 1);
    expect(roundedScore(7), 5);
  });

  test('weeklyTrend starts weeks on Monday and leaves empty weeks null', () {
    final result = weeklyTrend(
      [
        entry(DateTime(2026, 11, 30, 8), mood: 1),
        entry(DateTime(2026, 12, 2, 8), mood: 1),
        entry(DateTime(2026, 12, 2, 20), mood: 4),
        entry(DateTime(2026, 12, 14, 8), mood: 5),
        entry(DateTime(2026, 12, 20, 22), mood: 3),
      ],
      DateTime(2026, 11, 30),
      DateTime(2026, 12, 20),
    );
    expect(result.length, 3);
    expect(result[0]!.start, DateTime(2026, 11, 30));
    expect(result[0]!.average, 2.0);
    expect(result[0]!.count, 3);
    expect(result[1], isNull);
    expect(result[2]!.start, DateTime(2026, 12, 14));
    expect(result[2]!.average, 4.0);
    expect(result[2]!.count, 2);
  });

  test('weeklyTrend gives a slot to a partial week at either end', () {
    // Wed 2 Dec to Tue 15 Dec touches the weeks of Nov 30, Dec 7 and Dec 14.
    final result = weeklyTrend(
      [
        entry(DateTime(2026, 12, 1, 8), mood: 5), // before the range
        entry(DateTime(2026, 12, 3, 8), mood: 3),
      ],
      DateTime(2026, 12, 2),
      DateTime(2026, 12, 15),
    );
    expect(result.length, 3);
    expect(result[0]!.average, 3.0);
    expect(result[0]!.count, 1);
  });

  test('dailyTrend has one slot per day and nulls the gaps', () {
    final result = dailyTrend(
      [
        entry(DateTime(2026, 12, 1, 8), mood: 4),
        entry(DateTime(2026, 12, 1, 9), mood: 5),
        entry(DateTime(2026, 12, 3, 8), mood: 2),
      ],
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 4),
    );
    expect(result.length, 4);
    expect(result[0]!.start, DateTime(2026, 12, 1));
    expect(result[0]!.average, 4.5);
    expect(result[0]!.count, 2);
    expect(result[1], isNull);
    expect(result[2]!.average, 2.0);
    expect(result[3], isNull);
  });

  test(
    'dailyTrend and weeklyTrend count days across daylight saving changes',
    () {
      // 90 days spans a DST change in most zones; the slot count must not drift.
      final a = DateTime(2026, 3, 1);
      final b = DateTime(2026, 5, 29);
      expect(dailyTrend(const [], a, b).length, 90);
      expect(weeklyTrend(const [], a, b).length, 14);
    },
  );

  test('feelingCounts sorts and folds the rest into other', () {
    final entries = <JournalModel>[];
    // feelings[i] appears (10 - i) times, so counts run 10, 9, ... 1.
    for (var i = 0; i < 10; i++) {
      for (var k = 0; k < 10 - i; k++) {
        entries.add(
          entry(DateTime(2026, 12, 2, 8), feelings: [feelings[i].id]),
        );
      }
    }
    entries.add(entry(DateTime(2026, 12, 2, 9), mood: 5)); // score only
    final result = feelingCounts(entries, from, to, top: 8);
    expect(result.length, 9);
    expect(result.take(8).map((c) => c.id), feelings.take(8).map((f) => f.id));
    expect(result.first.count, 10);
    expect(result.last.id, 'other');
    expect(result.last.count, 3); // 2 + 1
  });

  test('feelingCounts counts an entry once per feeling and breaks ties', () {
    final result = feelingCounts(
      [
        entry(DateTime(2026, 12, 2), feelings: ['calm', 'calm', 'happy']),
        entry(DateTime(2026, 12, 3), feelings: ['calm']),
        entry(DateTime(2026, 12, 4), feelings: ['zeta', 'angry', 'alpha']),
        entry(DateTime(2026, 12, 5), feelings: ['happy'], deleted: true),
      ],
      from,
      to,
    );
    expect(result.map((c) => '${c.id}:${c.count}'), [
      'calm:2',
      'happy:1',
      'angry:1',
      'alpha:1', // unknown ids sort after known ones, by id
      'zeta:1',
    ]);
  });

  test('moodLinks finds brighter and harder labels and places', () {
    final entries = <JournalModel>[
      for (var d = 1; d <= 3; d++)
        entry(DateTime(2026, 12, d, 9), mood: 5, labels: ['beach']),
      for (var d = 4; d <= 6; d++)
        entry(DateTime(2026, 12, d, 9), mood: 1, address: 'Office'),
      for (var d = 7; d <= 8; d++)
        entry(DateTime(2026, 12, d, 9), mood: 5, labels: ['gym']),
      for (final m in [4, 4, 3, 3, 3])
        entry(DateTime(2026, 12, 9, 9), mood: m, labels: ['walk']),
      for (final m in [2, 2, 1, 1]) entry(DateTime(2026, 12, 10, 9), mood: m),
      entry(DateTime(2026, 12, 11, 9), labels: ['unscored'], address: ''),
    ];
    // Overall: 51 / 17 = 3.0
    final links = moodLinks(entries, from, to);
    expect(links.brighter.map((l) => l.name), ['beach']);
    expect(links.brighter.single.average, 5.0);
    expect(links.brighter.single.count, 3);
    expect(links.harder.map((l) => l.name), ['Office']);
    expect(links.harder.single.average, 1.0);
  });

  test('moodLinks keeps a label and a place with the same name apart', () {
    final entries = <JournalModel>[
      for (var d = 1; d <= 3; d++)
        entry(DateTime(2026, 12, d, 9), mood: 5, labels: ['Office']),
      for (var d = 4; d <= 6; d++)
        entry(DateTime(2026, 12, d, 9), mood: 1, address: 'Office'),
      for (var d = 7; d <= 9; d++) entry(DateTime(2026, 12, d, 9), mood: 3),
    ];
    final links = moodLinks(entries, from, to);
    expect(links.brighter.single.name, 'Office');
    expect(links.brighter.single.kind, MoodLinkKind.label);
    expect(links.brighter.single.average, 5.0);
    expect(links.harder.single.name, 'Office');
    expect(links.harder.single.kind, MoodLinkKind.place);
    expect(links.harder.single.average, 1.0);
  });

  test('dates are bucketed by local day, not the UTC day of a timestamp', () {
    final utc = DateTime.utc(2026, 12, 3, 23, 30);
    final local = utc.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    final entries = [entry(utc, mood: 4)];
    expect(dailyAverages(entries, from, to), {day: 4.0});
    final daily = dailyTrend(entries, day, day);
    expect(daily.single!.start, day);
    final weekly = weeklyTrend(entries, day, day);
    expect(weekly.single!.count, 1);
  });

  test('moodLinks sorts the strongest first', () {
    final entries = <JournalModel>[
      for (var i = 0; i < 3; i++)
        entry(DateTime(2026, 12, 1 + i), mood: 4, labels: ['a']),
      for (var i = 0; i < 3; i++)
        entry(DateTime(2026, 12, 5 + i), mood: 5, labels: ['b']),
      for (var i = 0; i < 6; i++) entry(DateTime(2026, 12, 10 + i), mood: 2),
    ];
    final links = moodLinks(entries, from, to);
    expect(links.brighter.map((l) => l.name), ['b', 'a']);
  });

  test('everything is empty for an empty range with no moods', () {
    final none = [
      entry(DateTime(2026, 12, 2), feelings: ['calm']),
      entry(DateTime(2026, 12, 3)),
    ];
    expect(dailyAverages(none, from, to), isEmpty);
    expect(weeklyTrend(none, from, to).every((p) => p == null), isTrue);
    expect(dailyTrend(none, from, to).every((p) => p == null), isTrue);
    expect(feelingCounts(const [], from, to), isEmpty);
    final links = moodLinks(none, from, to);
    expect(links.brighter, isEmpty);
    expect(links.harder, isEmpty);
    expect(dailyAverages(const [], from, to), isEmpty);
  });
}
