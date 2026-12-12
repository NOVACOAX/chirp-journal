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

  test('update writes the day of the latest clip', () async {
    // * A day, not a yes/no: the widget compares it with today itself, so
    // * the tick goes at midnight even when Chirp isn't opened.
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await HomeWidgetSync.update(clipDay: DateTime(2026, 12, 3, 22, 15));
    debugDefaultTargetPlatformOverride = null;
    expect(calls.map((c) => c.method), ['saveWidgetData', 'updateWidget']);
    expect(calls.first.arguments, {'id': 'clip_day', 'data': '2026-12-03'});
    // * Fully named: debug builds add .debug to the app id, not the package.
    expect(
      (calls.last.arguments as Map)['qualifiedAndroidName'],
      'com.magpiethebrand.journal.CaptureWidgetProvider',
    );
  });

  test('no clip today writes an empty day', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await HomeWidgetSync.update(clipDay: null);
    debugDefaultTargetPlatformOverride = null;
    expect(calls.first.arguments, {'id': 'clip_day', 'data': ''});
  });

  test('update does nothing on iOS', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await HomeWidgetSync.update(clipDay: DateTime(2026, 12, 3));
    debugDefaultTargetPlatformOverride = null;
    expect(calls, isEmpty);
  });

  test('the same value is not sent twice', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await HomeWidgetSync.update(clipDay: null);
    await HomeWidgetSync.update(clipDay: null);
    debugDefaultTargetPlatformOverride = null;
    expect(calls.where((c) => c.method == 'updateWidget'), hasLength(1));
  });
}
