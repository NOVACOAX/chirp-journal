import 'dart:async';

import 'package:chirp_journal/config/quick_actions.dart';
import 'package:chirp_journal/services/app_actions.dart';
import 'package:chirp_journal/services/clips.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:home_widget/home_widget.dart';

/// The Android capture widget (`CaptureWidgetProvider.kt`): keeps its
/// "today has a clip" tick current and turns its button taps
/// (`chirp://action/<shortcut type>`) into [AppActions]. Does nothing on
/// iOS, which has no widget.
abstract final class HomeWidgetSync {
  static const androidName = 'CaptureWidgetProvider';
  static const qualifiedName = 'com.magpiethebrand.journal.$androidName';

  /// The day of today's clip as yyyy-MM-dd, or ''. The widget compares it
  /// with its own today, so the tick goes at midnight without the app.
  static const _clipDayKey = 'clip_day';

  static const _actions = {
    quickNewEntry,
    quickNewPhotoEntry,
    quickNewVideoEntry,
    quickNewVoiceEntry,
    quickTodaysClip,
  };

  static String? _sent;
  static StreamSubscription<Uri?>? _clicks;
  static AppLifecycleListener? _lifecycle;

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @visibleForTesting
  static void resetForTest() => _sent = null;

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
    if (!_android) return;
    try {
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

  /// Tells the widget the day of today's clip ([clipDay], null for none).
  /// Sends only changes, unless [force] (on start and resume).
  static Future<void> update({
    required DateTime? clipDay,
    bool force = false,
  }) async {
    if (!_android) return;
    String two(int n) => n.toString().padLeft(2, '0');
    final day = clipDay == null
        ? ''
        : '${clipDay.year}-${two(clipDay.month)}-${two(clipDay.day)}';
    if (!force && _sent == day) return;
    _sent = day;
    try {
      await HomeWidget.saveWidgetData<String>(_clipDayKey, day);
      // * By full class name: debug builds add .debug to the app id, which
      // * home_widget would otherwise put in front of [androidName].
      await HomeWidget.updateWidget(qualifiedAndroidName: qualifiedName);
    } catch (e) {
      if (kDebugMode) print('Home widget update failed: $e');
    }
  }

  /// [update] from the clips in the journal now.
  static Future<void> refresh({bool force = false}) {
    final now = DateTime.now();
    return update(
      clipDay: clipForDay(clipEntriesList, now) != null ? now : null,
      force: force,
    );
  }
}
