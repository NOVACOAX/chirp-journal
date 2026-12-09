/// Decides which local notifications to schedule. Pure Dart so it can be
/// tested without the plugin; `notifications.dart` does the scheduling.
library;

import 'package:chirp_journal/services/home_rows.dart';
import 'package:chirp_journal/services/prompt_library.dart';

/// The user's notification settings.
class NotificationPrefs {
  const NotificationPrefs({
    this.dailyEnabled = false,
    this.dailyHour = 21,
    this.dailyMinute = 0,
    this.onThisDayEnabled = false,
    this.streakEnabled = false,
  });

  final bool dailyEnabled;
  final int dailyHour;
  final int dailyMinute;
  final bool onThisDayEnabled;
  final bool streakEnabled;

  bool get anyEnabled => dailyEnabled || onThisDayEnabled || streakEnabled;

  NotificationPrefs copyWith({
    bool? dailyEnabled,
    int? dailyHour,
    int? dailyMinute,
    bool? onThisDayEnabled,
    bool? streakEnabled,
  }) => NotificationPrefs(
    dailyEnabled: dailyEnabled ?? this.dailyEnabled,
    dailyHour: dailyHour ?? this.dailyHour,
    dailyMinute: dailyMinute ?? this.dailyMinute,
    onThisDayEnabled: onThisDayEnabled ?? this.onThisDayEnabled,
    streakEnabled: streakEnabled ?? this.streakEnabled,
  );
}

enum NotificationKind { daily, onThisDay, streak }

/// Payloads, also used by [AppActions] when a notification is tapped.
const String newEntryPayload = 'reminder_new_entry';

/// The daily reminder's payload when it carries a prompt: tapping it starts
/// an entry from that prompt.
String promptPayload(String promptId) => '$newEntryPayload:$promptId';

/// The prompt id in a [promptPayload], or null for any other payload.
String? promptIdFromPayload(String payload) {
  const prefix = '$newEntryPayload:';
  if (!payload.startsWith(prefix)) return null;
  final id = payload.substring(prefix.length);
  return id.isEmpty ? null : id;
}

const String onThisDayPayload = 'on_this_day';

class PlannedNotification {
  const PlannedNotification({
    required this.id,
    required this.kind,
    required this.at,
    required this.title,
    required this.body,
    required this.payload,
  });

  final int id;
  final NotificationKind kind;

  /// Local wall-clock time.
  final DateTime at;
  final String title;
  final String body;
  final String payload;
}

/// Notifications are scheduled this many days ahead and re-planned whenever
/// the app opens or the journal changes. iOS allows 64 pending
/// notifications; this plan uses at most 2 × 14 + 1.
const int notificationWindowDays = 14;
const int onThisDayHour = 9;
const int streakHour = 20;

const int _dailyIdBase = 1000;
const int _onThisDayIdBase = 2000;
const int _streakIdBase = 3000;

/// Whether [id] belongs to a notification this planner creates.
bool isPlannedNotificationId(int id) =>
    (id >= _dailyIdBase && id < _dailyIdBase + 100) ||
    (id >= _onThisDayIdBase && id < _onThisDayIdBase + 100) ||
    (id >= _streakIdBase && id < _streakIdBase + 100);

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// Consecutive days with an entry, counting back from [day].
int streakEndingOn(Set<DateTime> days, DateTime day) {
  var count = 0;
  var cursor = _day(day);
  while (days.contains(cursor)) {
    count++;
    cursor = DateTime(cursor.year, cursor.month, cursor.day - 1);
  }
  return count;
}

/// Plans the notifications for the next [notificationWindowDays] days.
///
/// - Daily reminder at the chosen time, but not today if there is already
///   an entry today.
/// - On This Day at 9:00 on days that have entries from past years.
/// - Streak alert at 20:00 today when today has no entry and the streak
///   through yesterday is at least 2 days. When today already has an entry,
///   tomorrow's alert is planned instead; writing tomorrow re-plans and
///   removes it.
List<PlannedNotification> planNotifications({
  required NotificationPrefs prefs,
  required Iterable<DateTime> entryTimes,
  required DateTime now,
  Prompt Function(DateTime day)? dailyPrompt,
}) {
  if (!prefs.anyEnabled) return [];

  final days = {for (final t in entryTimes) _day(t)};
  final today = _day(now);
  final wroteToday = days.contains(today);
  final plan = <PlannedNotification>[];

  // * Month-day -> years with entries, for On This Day.
  final yearsByMonthDay = <int, List<int>>{};
  for (final day in days) {
    (yearsByMonthDay[day.month * 100 + day.day] ??= []).add(day.year);
  }

  for (var i = 0; i < notificationWindowDays; i++) {
    final day = DateTime(today.year, today.month, today.day + i);

    if (prefs.dailyEnabled && !(i == 0 && wroteToday)) {
      final at = DateTime(
        day.year,
        day.month,
        day.day,
        prefs.dailyHour,
        prefs.dailyMinute,
      );
      if (at.isAfter(now)) {
        final prompt = dailyPrompt?.call(day);
        plan.add(
          PlannedNotification(
            id: _dailyIdBase + i,
            kind: NotificationKind.daily,
            at: at,
            title: prompt == null ? 'Time to write' : "Today's prompt",
            body: prompt?.text ?? 'How was today? A few lines is enough.',
            payload: prompt == null
                ? newEntryPayload
                : promptPayload(prompt.id),
          ),
        );
      }
    }

    if (prefs.onThisDayEnabled) {
      final years =
          (yearsByMonthDay[day.month * 100 + day.day] ?? const [])
              .where(
                (year) => isOnThisDay(DateTime(year, day.month, day.day), day),
              )
              .toList()
            ..sort();
      final at = DateTime(day.year, day.month, day.day, onThisDayHour);
      if (years.isNotEmpty && at.isAfter(now)) {
        plan.add(
          PlannedNotification(
            id: _onThisDayIdBase + i,
            kind: NotificationKind.onThisDay,
            at: at,
            title: 'On this day',
            body: years.length == 1
                ? 'You wrote on this day in ${years.single}.'
                : 'You wrote on this day in ${years.length} past years.',
            payload: onThisDayPayload,
          ),
        );
      }
    }
  }

  if (prefs.streakEnabled) {
    if (!wroteToday) {
      final yesterday = DateTime(today.year, today.month, today.day - 1);
      final streak = streakEndingOn(days, yesterday);
      final at = DateTime(today.year, today.month, today.day, streakHour);
      if (streak >= 2 && at.isAfter(now)) {
        plan.add(_streak(_streakIdBase, at, streak));
      }
    } else {
      final streak = streakEndingOn(days, today);
      if (streak >= 2) {
        final at = DateTime(today.year, today.month, today.day + 1, streakHour);
        plan.add(_streak(_streakIdBase + 1, at, streak));
      }
    }
  }

  return plan;
}

PlannedNotification _streak(int id, DateTime at, int streak) =>
    PlannedNotification(
      id: id,
      kind: NotificationKind.streak,
      at: at,
      title: 'Keep your $streak-day streak',
      body: "You haven't written today yet.",
      payload: newEntryPayload,
    );
