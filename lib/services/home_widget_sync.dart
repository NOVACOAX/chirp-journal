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
  static const _hasClipKey = 'has_clip_today';

  static const _actions = {
    quickNewEntry,
    quickNewPhotoEntry,
    quickNewVideoEntry,
    quickNewVoiceEntry,
    quickTodaysClip,
  };

  static bool? _sent;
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

  /// Shows or hides the tick on Today's second. Sends only changes, unless
  /// [force] (on start and resume, as a new day may have begun).
  static Future<void> update({
    required bool hasClipToday,
    bool force = false,
  }) async {
    if (!_android) return;
    if (!force && _sent == hasClipToday) return;
    _sent = hasClipToday;
    try {
      await HomeWidget.saveWidgetData<bool>(_hasClipKey, hasClipToday);
      await HomeWidget.updateWidget(androidName: androidName);
    } catch (e) {
      if (kDebugMode) print('Home widget update failed: $e');
    }
  }

  /// [update] from the clips in the journal now.
  static Future<void> refresh({bool force = false}) => update(
    hasClipToday: clipForDay(clipEntriesList, DateTime.now()) != null,
    force: force,
  );
}
