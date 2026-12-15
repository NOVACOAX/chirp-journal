/// Decides which local notifications to schedule. Pure Dart so it can be
/// tested without the plugin; `notifications.dart` does the scheduling.
library;

import 'package:intl/intl.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/home_rows.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:chirp_journal/services/streaks.dart';

/// When the entries notifications may mention were written: never vault or
/// waiting entries, locked or not.
List<DateTime> notifiableEntryTimes(Iterable<JournalModel> entries) => [
  for (final entry in entries)
    if (entry.timestamp != null && entry.privacyLevel == 0) entry.timestamp!,
];

/// The user's notification settings.
class NotificationPrefs {
  const NotificationPrefs({
    this.dailyEnabled = false,
    this.dailyHour = 21,
    this.dailyMinute = 0,
    this.onThisDayEnabled = false,
    this.streakEnabled = false,
    this.clipEnabled = false,
    this.clipHour = 20,
    this.clipMinute = 0,
    this.gratitudeEnabled = false,
  });

  final bool dailyEnabled;
  final int dailyHour;
  final int dailyMinute;
  final bool onThisDayEnabled;
  final bool streakEnabled;

  /// The One second a day reminder.
  final bool clipEnabled;
  final int clipHour;
  final int clipMinute;

  /// "Shiny moments from Nib": a good past entry, at most twice a week.
  final bool gratitudeEnabled;

  bool get anyEnabled =>
      dailyEnabled ||
      onThisDayEnabled ||
      streakEnabled ||
      clipEnabled ||
      gratitudeEnabled;

  NotificationPrefs copyWith({
    bool? dailyEnabled,
    int? dailyHour,
    int? dailyMinute,
    bool? onThisDayEnabled,
    bool? streakEnabled,
    bool? clipEnabled,
    int? clipHour,
    int? clipMinute,
    bool? gratitudeEnabled,
  }) => NotificationPrefs(
    dailyEnabled: dailyEnabled ?? this.dailyEnabled,
    dailyHour: dailyHour ?? this.dailyHour,
    dailyMinute: dailyMinute ?? this.dailyMinute,
    onThisDayEnabled: onThisDayEnabled ?? this.onThisDayEnabled,
    streakEnabled: streakEnabled ?? this.streakEnabled,
    clipEnabled: clipEnabled ?? this.clipEnabled,
    clipHour: clipHour ?? this.clipHour,
    clipMinute: clipMinute ?? this.clipMinute,
    gratitudeEnabled: gratitudeEnabled ?? this.gratitudeEnabled,
  );
}

enum NotificationKind { daily, onThisDay, streak, clip, gratitude }

/// Payloads, also used by [AppActions] when a notification is tapped.
const String newEntryPayload = 'reminder_new_entry';

/// A shiny-moment reminder's payload: tapping it opens entry [entryId].
String shinyPayload(String entryId) => 'shiny:$entryId';

/// The entry id in a [shinyPayload], or null for any other payload.
String? shinyEntryIdFromPayload(String payload) =>
    payload.startsWith('shiny:') ? payload.substring(6) : null;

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

/// The One second a day reminder's payload: opens the add sheet for today.
const String clipReminderPayload = 'reminder_clip';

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
/// notifications; this plan uses at most 3 × 14 + 1.
const int notificationWindowDays = 14;
const int onThisDayHour = 9;
const int streakHour = 20;

const int _dailyIdBase = 1000;
const int _onThisDayIdBase = 2000;
const int _streakIdBase = 3000;
const int _clipIdBase = 4000;
const int _gratitudeIdBase = 5000;

/// Whether [id] belongs to a notification this planner creates.
bool isPlannedNotificationId(int id) =>
    (id >= _dailyIdBase && id < _dailyIdBase + 100) ||
    (id >= _onThisDayIdBase && id < _onThisDayIdBase + 100) ||
    (id >= _streakIdBase && id < _streakIdBase + 100) ||
    (id >= _clipIdBase && id < _clipIdBase + 100) ||
    (id >= _gratitudeIdBase && id < _gratitudeIdBase + 100);

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// Plans the notifications for the next [notificationWindowDays] days.
///
/// - Daily reminder at the chosen time, but not today if there is already
///   an entry today.
/// - On This Day at 9:00 on days that have entries from past years.
/// - Streak alert at 20:00 today when [streak] isn't written today and its
///   `current` (through yesterday) is at least 2 days. When today is
///   already written, tomorrow's alert is planned instead; writing tomorrow
///   re-plans and removes it. No alert without a [streak].
/// - One second a day reminder at its time, but not today once today has a
///   clip ([clipDays]: the clips' times).
List<PlannedNotification> planNotifications({
  required NotificationPrefs prefs,
  required Iterable<DateTime> entryTimes,
  required DateTime now,
  StreakState? streak,
  Prompt Function(DateTime day)? dailyPrompt,
  Iterable<DateTime> clipDays = const [],
  ({String entryId, DateTime date})? Function(DateTime day)? shinyMoment,
}) {
  if (!prefs.anyEnabled) return [];

  final days = {for (final t in entryTimes) _day(t)};
  final today = _day(now);
  final wroteToday = days.contains(today);
  final clipToday = clipDays.any((t) => _day(t) == today);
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

    if (prefs.clipEnabled && !(i == 0 && clipToday)) {
      final at = DateTime(
        day.year,
        day.month,
        day.day,
        prefs.clipHour,
        prefs.clipMinute,
      );
      if (at.isAfter(now)) {
        plan.add(
          PlannedNotification(
            id: _clipIdBase + i,
            kind: NotificationKind.clip,
            at: at,
            title: 'One second a day',
            body: "Catch today's second",
            payload: clipReminderPayload,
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

  if (prefs.streakEnabled && streak != null && streak.current >= 2) {
    if (!streak.writtenToday) {
      final at = DateTime(today.year, today.month, today.day, streakHour);
      if (at.isAfter(now)) plan.add(_streak(_streakIdBase, at, streak));
    } else {
      final at = DateTime(today.year, today.month, today.day + 1, streakHour);
      plan.add(_streak(_streakIdBase + 1, at, streak));
    }
  }

  if (prefs.gratitudeEnabled && shinyMoment != null) {
    _planShiny(plan, prefs, today, now, shinyMoment);
  }

  return plan;
}

/// Whether shiny moments may come on [day]: two days a week, the same
/// ones every week (Tuesdays and Saturdays).
bool isShinyDay(DateTime day) =>
    day.weekday == DateTime.tuesday || day.weekday == DateTime.saturday;

/// Shiny moments at the daily reminder time on two fixed days of each
/// week (3 and 4 days apart), so re-planning on any day gives the same
/// days. A day with an On This Day, clip or streak notification is
/// skipped. A shiny moment takes the place of that day's daily reminder.
void _planShiny(
  List<PlannedNotification> plan,
  NotificationPrefs prefs,
  DateTime today,
  DateTime now,
  ({String entryId, DateTime date})? Function(DateTime day) shinyMoment,
) {
  final busy = {
    for (final p in plan)
      if (p.kind != NotificationKind.daily) _day(p.at),
  };
  for (var i = 0; i < notificationWindowDays; i++) {
    final day = DateTime(today.year, today.month, today.day + i);
    if (!isShinyDay(day) || busy.contains(day)) continue;
    final at = DateTime(
      day.year,
      day.month,
      day.day,
      prefs.dailyHour,
      prefs.dailyMinute,
    );
    if (!at.isAfter(now)) continue;
    final moment = shinyMoment(day);
    if (moment == null) continue;
    plan.removeWhere(
      (p) => p.kind == NotificationKind.daily && _day(p.at) == day,
    );
    plan.add(
      PlannedNotification(
        id: _gratitudeIdBase + i,
        kind: NotificationKind.gratitude,
        at: at,
        title: 'A shiny moment',
        body:
            'Nib found a shiny moment from '
            '${DateFormat('d MMMM').format(moment.date)}.',
        payload: shinyPayload(moment.entryId),
      ),
    );
  }
}

PlannedNotification _streak(int id, DateTime at, StreakState streak) =>
    PlannedNotification(
      id: id,
      kind: NotificationKind.streak,
      at: at,
      title: 'Keep your ${streak.current}-day streak',
      body: streak.freezes > 0
          ? "You haven't written today yet. "
                'A freeze will cover today if you miss it.'
          : "You haven't written today yet.",
      payload: newEntryPayload,
    );
