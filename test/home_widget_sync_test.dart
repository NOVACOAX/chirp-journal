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

  test('update writes has_clip_today', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await HomeWidgetSync.update(hasClipToday: true);
    debugDefaultTargetPlatformOverride = null;
    expect(calls.map((c) => c.method), ['saveWidgetData', 'updateWidget']);
    expect(calls.first.arguments, {'id': 'has_clip_today', 'data': true});
    expect((calls.last.arguments as Map)['android'], 'CaptureWidgetProvider');
  });

  test('update does nothing on iOS', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    await HomeWidgetSync.update(hasClipToday: true);
    debugDefaultTargetPlatformOverride = null;
    expect(calls, isEmpty);
  });

  test('the same value is not sent twice', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await HomeWidgetSync.update(hasClipToday: false);
    await HomeWidgetSync.update(hasClipToday: false);
    debugDefaultTargetPlatformOverride = null;
    expect(calls.where((c) => c.method == 'updateWidget'), hasLength(1));
  });
}
