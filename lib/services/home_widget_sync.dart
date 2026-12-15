import 'dart:async';

import 'package:chirp_journal/config/quick_actions.dart';
import 'package:chirp_journal/services/app_actions.dart';
import 'package:chirp_journal/services/clips.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:home_widget/home_widget.dart';

/// The home-screen widgets (Android: `CaptureWidgetProvider.kt`,
/// `SmallWidgetProvider.kt`; iPhone: `ios/ChirpWidgets`, Lock Screen too).
/// Keeps today's clip tick and the streak current, and turns their taps
/// (`chirp://action/<type>`) into [AppActions]. Nothing from an entry is
/// ever sent: a Lock Screen is for anyone to see.
abstract final class HomeWidgetSync {
  static const _package = 'com.magpiethebrand.journal';
  static const _androidNames = ['CaptureWidgetProvider', 'SmallWidgetProvider'];

  /// The kinds in ChirpWidgets.swift.
  static const _iosKinds = [
    'ChirpCapture',
    'ChirpSmall',
    'ChirpLockWrite',
    'ChirpLockStreak',
  ];

  /// Where the iPhone app and its widgets share data.
  static const _appGroup = 'group.$_package';

  /// The day of today's clip as yyyy-MM-dd, or ''. The widget compares it
  /// with its own today, so the tick goes at midnight without the app.
  static const _clipDayKey = 'clip_day';

  /// The last day something was written, if that's today, or ''.
  static const _writtenDayKey = 'written_day';

  /// `yyyy-MM-dd:n0,n1,…`: the streak to show on that day and each day
  /// after if nothing more is written, or '' when signed out.
  static const _streakPlanKey = 'streak_plan';

  static const _actions = {
    quickNewEntry,
    quickNewPhotoEntry,
    quickNewVideoEntry,
    quickNewVoiceEntry,
    quickTodaysClip,
    openStreaks,
  };

  static final _sent = <String, String>{};
  static StreamSubscription<Uri?>? _clicks;
  static AppLifecycleListener? _lifecycle;

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static bool get _ios =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @visibleForTesting
  static void resetForTest() => _sent.clear();

  /// The shortcut type a widget button's [uri] stands for, or null.
  static String? actionFromUri(Uri? uri) {
    if (uri == null || uri.scheme != 'chirp' || uri.host != 'action') {
      return null;
    }
    final segments = uri.pathSegments;
    if (segments.isEmpty) return null;
    final type = segments.first;
    return _actions.contains(type) ? type : null;
  }

  /// Listens for widget taps, and handles the tap that opened the app.
  static Future<void> start() async {
    if (!_android && !_ios) return;
    try {
      if (_ios) await HomeWidget.setAppGroupId(_appGroup);
      _clicks ??= HomeWidget.widgetClicked.listen(_handle);
      // * A new day may have begun while the app was away.
      _lifecycle ??= AppLifecycleListener(onResume: () => refresh(force: true));
      _handle(await HomeWidget.initiallyLaunchedFromHomeWidget());
    } catch (e) {
      if (kDebugMode) print('Home widget start failed: $e');
    }
  }

  static void _handle(Uri? uri) {
    final action = actionFromUri(uri);
    if (action != null) AppActions.handle(action);
  }

  static String _date(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}';
  }

  /// Saves [values] for the widgets and redraws them. Sends only changes,
  /// unless [force].
  static Future<void> _send(
    Map<String, String> values, {
    bool force = false,
  }) async {
    if (!_android && !_ios) return;
    final changed = {
      for (final e in values.entries)
        if (force || _sent[e.key] != e.value) e.key: e.value,
    };
    if (changed.isEmpty) return;
    _sent.addAll(changed);
    try {
      if (_ios) await HomeWidget.setAppGroupId(_appGroup);
      for (final e in changed.entries) {
        await HomeWidget.saveWidgetData<String>(e.key, e.value);
      }
      if (_ios) {
        for (final kind in _iosKinds) {
          await HomeWidget.updateWidget(iOSName: kind);
        }
      } else {
        // * By full class name: debug builds add .debug to the app id, which
        // * home_widget would otherwise put in front of the name.
        for (final name in _androidNames) {
          await HomeWidget.updateWidget(
            qualifiedAndroidName: '$_package.$name',
          );
        }
      }
    } catch (e) {
      if (kDebugMode) print('Home widget update failed: $e');
    }
  }

  /// Tells the widgets the day of today's clip ([clipDay], null for none).
  /// [force] on start and resume.
  static Future<void> update({
    required DateTime? clipDay,
    bool force = false,
  }) =>
      _send({_clipDayKey: clipDay == null ? '' : _date(clipDay)}, force: force);

  /// Tells the widgets the streak: [forecast] from `streakForecast`.
  static Future<void> updateStreak({
    required List<int> forecast,
    required bool writtenToday,
    required DateTime now,
  }) => _send({
    _writtenDayKey: writtenToday ? _date(now) : '',
    _streakPlanKey: '${_date(now)}:${forecast.join(',')}',
  });

  /// Signed out: no tick, no streak.
  static Future<void> clear() =>
      _send({_clipDayKey: '', _writtenDayKey: '', _streakPlanKey: ''});

  /// [update] from the clips in the journal now.
  static Future<void> refresh({bool force = false}) {
    final now = DateTime.now();
    return update(
      clipDay: clipForDay(clipEntriesList, now) != null ? now : null,
      force: force,
    );
  }
}
