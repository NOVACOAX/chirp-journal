import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:chirp_journal/services/prompts.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 12, 9, 12);

JournalModel _entry(
  String id,
  DateTime at, {
  int? mood,
  List<String> feelings = const [],
  String? promptId,
  bool deleted = false,
  int privacy = 0,
}) {
  final e = JournalModel(
    id: id,
    timestamp: at,
    mood: mood,
    promptId: promptId,
    privacyLevel: privacy,
    feelings: feelings,
  );
  if (deleted) e.deletedAt = at;
  return e;
}

void main() {
  group('library', () {
    test('ids are unique', () {
      final ids = prompts.map((p) => p.id).toList();
      expect(ids.toSet().length, ids.length);
    });

    test('every topic has at least 8 prompts', () {
      for (final t in PromptTopic.values) {
        expect(
          prompts.where((p) => p.topic == t).length,
          greaterThanOrEqualTo(8),
          reason: t.name,
        );
      }
    });

    test('texts are short and non-empty', () {
      for (final p in prompts) {
        expect(p.text.trim(), isNotEmpty, reason: p.id);
        expect(p.text.length, lessThan(120), reason: p.id);
      }
    });

    test('promptById finds each, null for unknown and null', () {
      for (final p in prompts) {
        expect(promptById(p.id), same(p));
      }
      expect(promptById('future-99'), isNull);
      expect(promptById(null), isNull);
    });

    test('every topic has a title', () {
      for (final t in PromptTopic.values) {
        expect(t.title, isNotEmpty);
      }
      expect(PromptTopic.smallJoys.title, 'Small joys');
    });
  });

  group('moodLean', () {
    MoodLean lean(int mood) => moodLean([
      _entry('a', _now.subtract(const Duration(hours: 2)), mood: mood),
    ], _now);

    test('scores map to leans', () {
      expect(lean(1), MoodLean.low);
      expect(lean(2), MoodLean.low);
      expect(lean(3), MoodLean.middle);
      expect(lean(4), MoodLean.high);
      expect(lean(5), MoodLean.high);
    });

    test('feelings alone use the first known feeling', () {
      final e = _entry('a', _now, feelings: ['zesty', 'sad']);
      expect(moodLean([e], _now), MoodLean.low);
    });

    test('entries older than three days are ignored', () {
      final e = _entry('a', _now.subtract(const Duration(days: 4)), mood: 1);
      expect(moodLean([e], _now), MoodLean.none);
    });

    test('deleted and private entries are ignored', () {
      expect(
        moodLean([_entry('a', _now, mood: 1, deleted: true)], _now),
        MoodLean.none,
      );
      expect(
        moodLean([_entry('a', _now, mood: 1, privacy: 2)], _now),
        MoodLean.none,
      );
    });

    test('the most recent mood wins', () {
      final entries = [
        _entry('a', _now.subtract(const Duration(hours: 1)), mood: 5),
        _entry('b', _now.subtract(const Duration(days: 1)), mood: 1),
      ];
      expect(moodLean(entries, _now), MoodLean.high);
      expect(moodLean(entries.reversed, _now), MoodLean.high);
    });

    test('entries without a mood are skipped', () {
      final entries = [
        _entry('a', _now.subtract(const Duration(hours: 1))),
        _entry('b', _now.subtract(const Duration(days: 1)), mood: 3),
      ];
      expect(moodLean(entries, _now), MoodLean.middle);
    });

    test('nothing gives none', () {
      expect(moodLean(const [], _now), MoodLean.none);
    });
  });

  group('promptForDay', () {
    test('same inputs give the same prompt', () {
      final a = promptForDay(_now, lean: MoodLean.low, entries: const []);
      final b = promptForDay(_now, lean: MoodLean.low, entries: const []);
      expect(a, same(b));
    });

    test('result comes from the lean topics', () {
      for (final lean in MoodLean.values) {
        for (var i = 0; i < 40; i++) {
          final day = _now.add(Duration(days: i));
          final p = promptForDay(day, lean: lean, entries: const []);
          expect(leanTopics[lean], contains(p.topic), reason: '$lean day $i');
        }
      }
    });

    test('looking back is never offered after a recent mood', () {
      for (final lean in [MoodLean.low, MoodLean.middle, MoodLean.high]) {
        for (var i = 0; i < 60; i++) {
          final p = promptForDay(
            _now.add(Duration(days: i)),
            lean: lean,
            entries: const [],
          );
          expect(p.topic, isNot(PromptTopic.lookingBack));
        }
      }
    });

    test('skips prompts used in the last 90 days', () {
      final pool = promptPool(MoodLean.low);
      final keep = pool[3];
      final entries = [
        for (final (i, p) in pool.indexed)
          if (p != keep)
            _entry(
              'e$i',
              _now.subtract(Duration(days: 10 + i % 50)),
              promptId: p.id,
            ),
      ];
      expect(
        promptForDay(_now, lean: MoodLean.low, entries: entries),
        same(keep),
      );
    });

    test('prompts used over 90 days ago can come back', () {
      final pool = promptPool(MoodLean.low);
      final entries = [
        for (final (i, p) in pool.indexed)
          _entry(
            'e$i',
            _now.subtract(const Duration(days: 100)),
            promptId: p.id,
          ),
      ];
      expect(
        promptForDay(_now, lean: MoodLean.low, entries: entries),
        same(promptForDay(_now, lean: MoodLean.low, entries: const [])),
      );
    });

    test('still returns a prompt when every one was used recently', () {
      final pool = promptPool(MoodLean.high);
      final entries = [
        for (final (i, p) in pool.indexed)
          _entry('e$i', _now.subtract(const Duration(days: 5)), promptId: p.id),
      ];
      final p = promptForDay(_now, lean: MoodLean.high, entries: entries);
      expect(leanTopics[MoodLean.high], contains(p.topic));
    });

    test('consecutive days differ', () {
      for (var i = 0; i < 30; i++) {
        final a = promptForDay(
          _now.add(Duration(days: i)),
          lean: MoodLean.none,
          entries: const [],
        );
        final b = promptForDay(
          _now.add(Duration(days: i + 1)),
          lean: MoodLean.none,
          entries: const [],
        );
        expect(a.id, isNot(b.id), reason: 'day $i');
      }
    });

    test('a pool spreads across topics over a week', () {
      final topics = {
        for (var i = 0; i < 7; i++)
          promptForDay(
            _now.add(Duration(days: i)),
            lean: MoodLean.none,
            entries: const [],
          ).topic,
      };
      expect(topics.length, greaterThan(3));
    });
  });

  group('shuffleOrder', () {
    test('starts with the first prompt and holds every prompt once', () {
      final first = promptPool(MoodLean.low)[5];
      final order = shuffleOrder(first, MoodLean.low);
      expect(order.first, same(first));
      expect(order.length, prompts.length);
      expect(order.map((p) => p.id).toSet().length, prompts.length);
    });

    test('the lean pool comes before other topics', () {
      final pool = promptPool(MoodLean.high);
      final order = shuffleOrder(pool.first, MoodLean.high);
      final head = order.take(pool.length).toSet();
      expect(head, pool.toSet());
    });

    test('a first prompt outside the pool still comes first', () {
      final outside = promptById('looking-back-01')!;
      final order = shuffleOrder(outside, MoodLean.low);
      expect(order.first, same(outside));
      expect(order.length, prompts.length);
    });
  });

  group('promptDayNumber', () {
    test('counts local days from 2020-01-01', () {
      expect(promptDayNumber(DateTime(2020, 1, 1)), 0);
      expect(promptDayNumber(DateTime(2020, 1, 2, 23, 59)), 1);
      expect(promptDayNumber(DateTime(2021, 1, 1)), 366);
    });
  });
}
