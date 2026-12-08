import 'package:chirp_journal/services/notification_planner.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // * Monday 2026-12-07, 10:00.
  final now = DateTime(2026, 12, 7, 10);

  List<PlannedNotification> plan(
    NotificationPrefs prefs,
    List<DateTime> entries, {
    DateTime? at,
  }) => planNotifications(prefs: prefs, entryTimes: entries, now: at ?? now);

  test('nothing is planned when every type is off', () {
    expect(plan(const NotificationPrefs(), [DateTime(2025, 12, 7)]), isEmpty);
  });

  group('daily reminder', () {
    const prefs = NotificationPrefs(
      dailyEnabled: true,
      dailyHour: 21,
      dailyMinute: 30,
    );

    test('one per day for 14 days at the chosen time', () {
      final daily = plan(prefs, []);
      expect(daily, hasLength(notificationWindowDays));
      expect(daily.first.at, DateTime(2026, 12, 7, 21, 30));
      expect(daily.last.at, DateTime(2026, 12, 20, 21, 30));
      expect(daily.map((n) => n.id).toSet(), hasLength(daily.length));
    });

    test('skips today when there is already an entry today', () {
      final daily = plan(prefs, [DateTime(2026, 12, 7, 8)]);
      expect(daily.first.at, DateTime(2026, 12, 8, 21, 30));
    });

    test('skips today when the time has passed', () {
      final daily = plan(prefs, [], at: DateTime(2026, 12, 7, 22));
      expect(daily.first.at, DateTime(2026, 12, 8, 21, 30));
    });
  });

  group('daily reminder with prompts', () {
    const prefs = NotificationPrefs(
      dailyEnabled: true,
      dailyHour: 21,
      dailyMinute: 30,
    );

    test('carries each day\'s prompt', () {
      final byDay = <DateTime, Prompt>{};
      Prompt pick(DateTime day) =>
          byDay[day] = prompts[day.day % prompts.length];
      final daily = planNotifications(
        prefs: prefs,
        entryTimes: const [],
        now: now,
        dailyPrompt: pick,
      );
      expect(daily, hasLength(notificationWindowDays));
      for (final n in daily) {
        final day = DateTime(n.at.year, n.at.month, n.at.day);
        final p = byDay[day]!;
        expect(n.title, "Today's prompt");
        expect(n.body, p.text);
        expect(n.payload, 'reminder_new_entry:${p.id}');
      }
    });

    test('without prompts the reminder is unchanged', () {
      final daily = plan(prefs, []);
      expect(daily.first.title, 'Time to write');
      expect(daily.first.payload, newEntryPayload);
    });
  });

  group('prompt payloads', () {
    test('round trip', () {
      expect(promptPayload('gratitude-01'), 'reminder_new_entry:gratitude-01');
      expect(
        promptIdFromPayload('reminder_new_entry:gratitude-01'),
        'gratitude-01',
      );
    });

    test('other payloads carry no prompt', () {
      expect(promptIdFromPayload(newEntryPayload), isNull);
      expect(promptIdFromPayload(onThisDayPayload), isNull);
      expect(promptIdFromPayload('reminder_new_entry:'), isNull);
    });
  });

  group('On This Day', () {
    const prefs = NotificationPrefs(onThisDayEnabled: true);

    test('only on days with entries from past years', () {
      final otd = plan(prefs, [
        DateTime(2025, 12, 9, 18),
        DateTime(2023, 12, 9, 7),
        DateTime(2024, 12, 12),
        DateTime(2026, 12, 1), // * This year: not a past year.
      ]);
      expect(otd.map((n) => n.at), [
        DateTime(2026, 12, 9, onThisDayHour),
        DateTime(2026, 12, 12, onThisDayHour),
      ]);
      expect(otd.first.body, 'You wrote on this day in 2 past years.');
      expect(otd.last.body, 'You wrote on this day in 2024.');
      expect(otd.first.payload, onThisDayPayload);
    });

    test("an entry written today doesn't count for today", () {
      expect(plan(prefs, [DateTime(2026, 12, 7, 8)]), isEmpty);
    });

    test("skips today's once 9:00 has passed", () {
      expect(plan(prefs, [DateTime(2025, 12, 7)]), isEmpty);
    });
  });

  group('streak alert', () {
    const prefs = NotificationPrefs(streakEnabled: true);

    test('tonight when today is missing and the streak is 2+', () {
      final alerts = plan(prefs, [
        DateTime(2026, 12, 5),
        DateTime(2026, 12, 6),
      ]);
      expect(alerts.single.at, DateTime(2026, 12, 7, streakHour));
      expect(alerts.single.title, 'Keep your 2-day streak');
    });

    test('nothing for a 1-day streak', () {
      expect(plan(prefs, [DateTime(2026, 12, 6)]), isEmpty);
    });

    test('tomorrow when today already has an entry', () {
      final alerts = plan(prefs, [
        DateTime(2026, 12, 6),
        DateTime(2026, 12, 7, 9),
      ]);
      expect(alerts.single.at, DateTime(2026, 12, 8, streakHour));
      expect(alerts.single.title, 'Keep your 2-day streak');
    });

    test('nothing once the evening has passed', () {
      expect(
        plan(prefs, [
          DateTime(2026, 12, 5),
          DateTime(2026, 12, 6),
        ], at: DateTime(2026, 12, 7, 21)),
        isEmpty,
      );
    });
  });

  test('streakEndingOn crosses month boundaries', () {
    final days = {
      DateTime(2026, 11, 30),
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 2),
    };
    expect(streakEndingOn(days, DateTime(2026, 12, 2)), 3);
    expect(streakEndingOn(days, DateTime(2026, 12, 3)), 0);
  });

  test('every planned id is recognised for cancelling', () {
    final all = plan(
      const NotificationPrefs(
        dailyEnabled: true,
        onThisDayEnabled: true,
        streakEnabled: true,
      ),
      [
        for (var i = 1; i <= 400; i++)
          DateTime(2026, 12, 7).subtract(Duration(days: i)),
      ],
    );
    expect(all.length, lessThanOrEqualTo(64));
    expect(all.every((n) => isPlannedNotificationId(n.id)), isTrue);
  });
}
