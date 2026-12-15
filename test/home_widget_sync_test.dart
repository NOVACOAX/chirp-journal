import 'package:chirp_journal/config/quick_actions.dart';
import 'package:chirp_journal/services/home_widget_sync.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('home_widget');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    HomeWidgetSync.resetForTest();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });
  });

  test('widget uri maps to action type', () {
    expect(
      HomeWidgetSync.actionFromUri(Uri.parse('chirp://action/todays_clip')),
      quickTodaysClip,
    );
    expect(
      HomeWidgetSync.actionFromUri(Uri.parse('chirp://action/new_entry')),
      quickNewEntry,
    );
    expect(
      HomeWidgetSync.actionFromUri(Uri.parse('chirp://action/format_disk')),
      isNull,
    );
    expect(HomeWidgetSync.actionFromUri(Uri.parse('https://x.io/a')), isNull);
    expect(HomeWidgetSync.actionFromUri(null), isNull);
  });

  test('the streak opens Streaks', () {
    expect(
      HomeWidgetSync.actionFromUri(
        Uri.parse('chirp://action/open_streaks?homeWidget'),
      ),
      openStreaks,
    );
  });

  Map<String, Object?> saved() => {
    for (final c in calls)
      if (c.method == 'saveWidgetData')
        (c.arguments as Map)['id'] as String: (c.arguments as Map)['data'],
  };

  Future<void> on(TargetPlatform p, Future<void> Function() run) async {
    debugDefaultTargetPlatformOverride = p;
    try {
      await run();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  test('update writes the day of the latest clip', () async {
    // * A day, not a yes/no: the widget compares it with today itself, so
    // * the tick goes at midnight even when Chirp isn't opened.
    await on(
      TargetPlatform.android,
      () => HomeWidgetSync.update(clipDay: DateTime(2026, 12, 3, 22, 15)),
    );
    expect(saved(), {'clip_day': '2026-12-03'});
    // * Fully named: debug builds add .debug to the app id, not the package.
    expect(
      [
        for (final c in calls)
          if (c.method == 'updateWidget')
            (c.arguments as Map)['qualifiedAndroidName'],
      ],
      [
        'com.magpiethebrand.journal.CaptureWidgetProvider',
        'com.magpiethebrand.journal.SmallWidgetProvider',
      ],
    );
  });

  test('the iPhone widgets get the same data through the app group', () async {
    await on(
      TargetPlatform.iOS,
      () => HomeWidgetSync.update(clipDay: DateTime(2026, 12, 3)),
    );
    expect(calls.first.method, 'setAppGroupId');
    expect(calls.first.arguments, {
      'groupId': 'group.com.magpiethebrand.journal',
    });
    expect(saved(), {'clip_day': '2026-12-03'});
    expect(
      [
        for (final c in calls)
          if (c.method == 'updateWidget') (c.arguments as Map)['ios'],
      ],
      ['ChirpCapture', 'ChirpSmall', 'ChirpLockWrite', 'ChirpLockStreak'],
    );
  });

  test('the streak goes as today and the days after', () async {
    await on(
      TargetPlatform.iOS,
      () => HomeWidgetSync.updateStreak(
        forecast: [8, 8, 8, 0],
        writtenToday: true,
        now: DateTime(2026, 12, 15, 22),
      ),
    );
    expect(saved(), {
      'written_day': '2026-12-15',
      'streak_plan': '2026-12-15:8,8,8,0',
    });
  });

  test('signing out clears the streak and the tick', () async {
    await on(TargetPlatform.android, () async {
      await HomeWidgetSync.updateStreak(
        forecast: [3],
        writtenToday: true,
        now: DateTime(2026, 12, 15),
      );
      calls.clear();
      await HomeWidgetSync.clear();
    });
    expect(saved(), {'clip_day': '', 'written_day': '', 'streak_plan': ''});
  });

  test('the same value is not sent twice', () async {
    await on(TargetPlatform.android, () async {
      await HomeWidgetSync.update(clipDay: null);
      await HomeWidgetSync.update(clipDay: null);
    });
    expect(calls.where((c) => c.method == 'updateWidget'), hasLength(2));
  });
}
