import 'dart:async';
import 'dart:io';

import 'package:chirp_journal/services/gratitude.dart';
import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/services/app_actions.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/notification_planner.dart';
import 'package:chirp_journal/services/streak_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:get/get.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:chirp_journal/services/prompts.dart';

/// Schedules the daily reminder, On This Day, streak and One second a day
/// notifications.
///
/// Notifications are planned [notificationWindowDays] ahead and re-planned
/// when the app starts or resumes (which also picks up time-zone changes)
/// and shortly after the journal changes. The plugin's boot receiver keeps
/// them across reboots.
class NotificationService with WidgetsBindingObserver {
  NotificationService._();

  static final NotificationService instance = NotificationService._();

  static const _kDaily = 'notifDailyEnabled';
  static const _kDailyHour = 'notifDailyHour';
  static const _kDailyMinute = 'notifDailyMinute';
  static const _kOnThisDay = 'notifOnThisDayEnabled';
  static const _kStreak = 'notifStreakEnabled';
  static const _kClip = 'notifClipEnabled';
  static const _kGratitude = 'notifGratitudeEnabled';
  static const _kClipHour = 'notifClipHour';
  static const _kClipMinute = 'notifClipMinute';

  static const _channels = {
    NotificationKind.daily: AndroidNotificationChannel(
      'daily_reminder',
      'Daily reminder',
      description: 'A reminder to write, at the time you choose.',
    ),
    NotificationKind.onThisDay: AndroidNotificationChannel(
      'on_this_day',
      'On This Day',
      description: 'Entries you wrote on the same date in past years.',
    ),
    NotificationKind.streak: AndroidNotificationChannel(
      'streak',
      'Streak alerts',
      description: "An evening alert when today's entry is missing.",
    ),
    NotificationKind.gratitude: AndroidNotificationChannel(
      'shiny_moments',
      'Shiny moments from Nib',
      description: 'Now and then, a good day from your journal.',
    ),
    NotificationKind.clip: AndroidNotificationChannel(
      'clip_reminder',
      'One second a day',
      description:
          "A reminder to catch today's second, at the time you choose.",
    ),
  };

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  Timer? _debounce;
  Future<void>? _rescheduling;

  NotificationPrefs get prefs => NotificationPrefs(
    dailyEnabled: sharedPreferences.getBool(_kDaily) ?? false,
    dailyHour: sharedPreferences.getInt(_kDailyHour) ?? 21,
    dailyMinute: sharedPreferences.getInt(_kDailyMinute) ?? 0,
    onThisDayEnabled: sharedPreferences.getBool(_kOnThisDay) ?? false,
    streakEnabled: sharedPreferences.getBool(_kStreak) ?? false,
    clipEnabled: sharedPreferences.getBool(_kClip) ?? false,
    clipHour: sharedPreferences.getInt(_kClipHour) ?? 20,
    clipMinute: sharedPreferences.getInt(_kClipMinute) ?? 0,
    gratitudeEnabled: sharedPreferences.getBool(_kGratitude) ?? false,
  );

  Future<void> savePrefs(NotificationPrefs value) async {
    await sharedPreferences.setBool(_kDaily, value.dailyEnabled);
    await sharedPreferences.setInt(_kDailyHour, value.dailyHour);
    await sharedPreferences.setInt(_kDailyMinute, value.dailyMinute);
    await sharedPreferences.setBool(_kOnThisDay, value.onThisDayEnabled);
    await sharedPreferences.setBool(_kStreak, value.streakEnabled);
    await sharedPreferences.setBool(_kClip, value.clipEnabled);
    await sharedPreferences.setInt(_kClipHour, value.clipHour);
    await sharedPreferences.setInt(_kClipMinute, value.clipMinute);
    await sharedPreferences.setBool(_kGratitude, value.gratitudeEnabled);
    await reschedule();
  }

  /// Sets up the plugin. Doesn't ask for permission; that happens the first
  /// time the user turns a notification on.
  Future<void> init() async {
    if (_initialized) return;
    try {
      tzdata.initializeTimeZones();
      await _updateLocalTimeZone();
      await _plugin.initialize(
        const InitializationSettings(
          android: AndroidInitializationSettings('notification_icon'),
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload != null) AppActions.handle(payload);
        },
      );
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      for (final channel in _channels.values) {
        await android?.createNotificationChannel(channel);
      }

      // * The app was opened by tapping one of our notifications.
      final launch = await _plugin.getNotificationAppLaunchDetails();
      final payload = launch?.notificationResponse?.payload;
      if ((launch?.didNotificationLaunchApp ?? false) && payload != null) {
        AppActions.handle(payload);
      }

      WidgetsBinding.instance.addObserver(this);
      _initialized = true;
    } catch (e) {
      if (kDebugMode) {
        print('Notification setup failed: $e');
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // * A new day or a new time zone may have started while in the background.
    if (state == AppLifecycleState.resumed) scheduleReschedule();
  }

  Future<void> _updateLocalTimeZone() async {
    try {
      final info = await FlutterTimezone.getLocalTimezone();
      tz.setLocalLocation(tz.getLocation(info.identifier));
    } catch (_) {
      // * Unknown zone name: keep the previous location (UTC at first).
    }
  }

  /// Stands in for the permission prompt in tests.
  @visibleForTesting
  Future<bool> Function()? permissionOverride;

  /// Asks for permission to post notifications (Android 13+ and iOS).
  /// Returns whether notifications are allowed.
  Future<bool> requestPermission() async {
    final override = permissionOverride;
    if (override != null) return override();
    if (Platform.isAndroid) {
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      return await ExternalActivity.run<bool?>(
            () async => await android?.requestNotificationsPermission(),
          ) ??
          false;
    }
    if (Platform.isIOS) {
      final ios = _plugin
          .resolvePlatformSpecificImplementation<
            IOSFlutterLocalNotificationsPlugin
          >();
      return await ExternalActivity.run<bool?>(
            () async => await ios?.requestPermissions(
              alert: true,
              badge: true,
              sound: true,
            ),
          ) ??
          false;
    }
    return false;
  }

  /// Re-plans after a short pause, so a burst of saves re-plans once.
  void scheduleReschedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), reschedule);
  }

  /// Cancels our pending notifications and plans them again.
  Future<void> reschedule() async {
    if (!_initialized) return;
    // * Never run two at once: the second would cancel the first's work.
    while (_rescheduling != null) {
      await _rescheduling;
    }
    final run = _reschedule();
    _rescheduling = run;
    try {
      await run;
    } finally {
      _rescheduling = null;
    }
  }

  Future<void> _reschedule() async {
    try {
      await _updateLocalTimeZone();
      await cancelPlanned();

      final current = prefs;
      if (!current.anyEnabled ||
          !Get.isRegistered<JournalEntriesController>()) {
        return;
      }

      final now = DateTime.now();
      final lean = moodLean(journalEntriesList, now);
      final plan = planNotifications(
        prefs: current,
        entryTimes: notifiableEntryTimes(journalEntriesList),
        now: now,
        // * Worked out again so a state from before midnight isn't used.
        streak: (StreakService.instance..recompute()).state.value,
        dailyPrompt: (day) =>
            promptForDay(day, lean: lean, entries: journalEntriesList),
        clipDays: [
          for (final clip in clipEntriesList)
            if (clip.timestamp != null) clip.timestamp!.toLocal(),
        ],
        shinyMoment: (day) => shinyMomentFor(day, journalEntriesList),
      );

      var mode = AndroidScheduleMode.inexactAllowWhileIdle;
      if (Platform.isAndroid) {
        final android = _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >();
        if (await android?.canScheduleExactNotifications() ?? false) {
          mode = AndroidScheduleMode.exactAllowWhileIdle;
        }
      }

      for (final n in plan) {
        final channel = _channels[n.kind]!;
        await _plugin.zonedSchedule(
          n.id,
          n.title,
          n.body,
          tz.TZDateTime.from(n.at, tz.local),
          NotificationDetails(
            android: AndroidNotificationDetails(
              channel.id,
              channel.name,
              channelDescription: channel.description,
              icon: 'notification_icon',
            ),
            iOS: const DarwinNotificationDetails(),
          ),
          androidScheduleMode: mode,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
          payload: n.payload,
        );
      }
    } catch (e) {
      if (kDebugMode) {
        print('Scheduling notifications failed: $e');
      }
    }
  }

  /// Cancels every pending notification this service planned. Called on
  /// sign-out, so the next user doesn't get the last user's reminders.
  Future<void> cancelPlanned() async {
    if (!_initialized) return;
    _debounce?.cancel();
    final pending = await _plugin.pendingNotificationRequests();
    for (final request in pending) {
      if (isPlannedNotificationId(request.id)) {
        await _plugin.cancel(request.id);
      }
    }
  }
}
