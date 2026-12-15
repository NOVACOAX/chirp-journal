import 'dart:math';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/gratitude.dart';
import 'package:chirp_journal/services/notification_planner.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 6, 15, 8);

JournalModel _e(
  String id,
  DateTime at, {
  int? mood = 5,
  int privacy = 0,
  String? promptId,
}) => JournalModel(
  id: id,
  timestamp: at,
  json: '[{"insert":"Secret words\\n"}]',
  mood: mood,
  privacyLevel: privacy,
  promptId: promptId,
);

void main() {
  test('pickShinyMoment skips vault, recent and young entries', () {
    final old = DateTime(2026, 3, 14);
    final entries = [
      _e('vault', old, privacy: 2),
      _e('waiting', old, privacy: 1),
      _e('young', DateTime(2026, 6, 1)),
      _e('meh', old, mood: 2),
      _e('used', old),
      _e('deleted', old)..deletedAt = DateTime(2026, 4, 1),
      _e('good', old, mood: 4),
    ];
    for (var seed = 0; seed < 20; seed++) {
      final pick = pickShinyMoment(
        entries,
        _now,
        Random(seed),
        recentlyUsed: {'used'},
      );
      expect(pick?.id, 'good');
    }
    expect(
      pickShinyMoment([_e('young', DateTime(2026, 6, 1))], _now, Random(1)),
      isNull,
    );
  });

  test('a gratitude prompt counts without a good mood', () {
    final e = _e(
      'g',
      DateTime(2026, 1, 1),
      mood: null,
      promptId: 'gratitude-1',
    );
    expect(
      pickShinyMoment(
        [e],
        _now,
        Random(1),
        isGratitudePrompt: (id) => true,
      )?.id,
      'g',
    );
  });

  test('planner caps gratitude at 2 per week and skips busy days', () {
    final plan = planNotifications(
      prefs: const NotificationPrefs(gratitudeEnabled: true),
      entryTimes: [DateTime(2025, 6, 17)], // On this day on the 17th.
      now: _now,
      shinyMoment: (day) => (entryId: 'good', date: DateTime(2026, 3, 14)),
    );
    final shiny = plan
        .where((p) => p.kind == NotificationKind.gratitude)
        .toList();
    expect(shiny, isNotEmpty);
    for (var week = 0; week < 2; week++) {
      final start = DateTime(2026, 6, 15 + week * 7);
      final end = start.add(const Duration(days: 7));
      expect(
        shiny.where((p) => !p.at.isBefore(start) && p.at.isBefore(end)).length,
        lessThanOrEqualTo(2),
      );
    }
    final busy = {
      for (final p in plan)
        if (p.kind != NotificationKind.gratitude)
          DateTime(p.at.year, p.at.month, p.at.day),
    };
    for (final p in shiny) {
      expect(busy.contains(DateTime(p.at.year, p.at.month, p.at.day)), isFalse);
      expect(p.at.hour, 21);
    }
    expect(shiny.every((p) => isPlannedNotificationId(p.id)), isTrue);
  });

  test('gratitude takes the daily reminder slot that day', () {
    final plan = planNotifications(
      prefs: const NotificationPrefs(
        gratitudeEnabled: true,
        dailyEnabled: true,
      ),
      entryTimes: const [],
      now: _now,
      shinyMoment: (day) => (entryId: 'good', date: DateTime(2026, 3, 14)),
    );
    final shinyDays = {
      for (final p in plan)
        if (p.kind == NotificationKind.gratitude)
          DateTime(p.at.year, p.at.month, p.at.day),
    };
    expect(shinyDays, isNotEmpty);
    for (final p in plan.where((p) => p.kind == NotificationKind.daily)) {
      expect(
        shinyDays.contains(DateTime(p.at.year, p.at.month, p.at.day)),
        isFalse,
      );
    }
  });

  test('notification body has no entry text', () {
    final plan = planNotifications(
      prefs: const NotificationPrefs(gratitudeEnabled: true),
      entryTimes: const [],
      now: _now,
      shinyMoment: (day) => (entryId: 'good', date: DateTime(2026, 3, 14)),
    );
    final p = plan.firstWhere((p) => p.kind == NotificationKind.gratitude);
    expect(p.title, 'A shiny moment');
    expect(p.body, 'Nib found a shiny moment from 14 March.');
    expect(p.body, isNot(contains('Secret')));
    expect(shinyEntryIdFromPayload(p.payload), 'good');
  });

  test('re-planning every day keeps shiny moments to 2 a week', () {
    final shinyDays = <DateTime>{};
    for (var d = 0; d < 28; d++) {
      final now = DateTime(2026, 6, 1 + d, 8);
      final plan = planNotifications(
        prefs: const NotificationPrefs(
          gratitudeEnabled: true,
          dailyEnabled: true,
        ),
        entryTimes: const [],
        now: now,
        shinyMoment: (day) => (entryId: 'good', date: DateTime(2026, 3, 14)),
      );
      // * What fires today is what today's plan has for today.
      for (final p in plan) {
        if (p.kind == NotificationKind.gratitude &&
            p.at.day == now.day &&
            p.at.month == now.month) {
          shinyDays.add(DateTime(p.at.year, p.at.month, p.at.day));
        }
      }
    }
    for (var start = 0; start + 7 <= 28; start++) {
      final from = DateTime(2026, 6, 1 + start);
      final to = from.add(const Duration(days: 7));
      final inWeek = shinyDays
          .where((d) => !d.isBefore(from) && d.isBefore(to))
          .length;
      expect(inWeek, lessThanOrEqualTo(2), reason: 'week from $from');
    }
    expect(shinyDays.length, greaterThanOrEqualTo(7));
  });
}
