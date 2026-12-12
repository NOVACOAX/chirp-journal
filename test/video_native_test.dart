import 'package:chirp_journal/services/video_native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('chirp/video');
  final calls = <MethodCall>[];

  void answer(Object? Function(MethodCall call) reply) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return reply(call);
        });
  }

  setUp(calls.clear);

  test('trim sends src startMs lengthMs dst', () async {
    answer((_) => null);
    await VideoNative.trim(
      src: '/a.mp4',
      startMs: 1200,
      lengthMs: 3000,
      dst: '/b.mp4',
    );
    expect(calls.single.method, 'trim');
    expect(calls.single.arguments, {
      'src': '/a.mp4',
      'startMs': 1200,
      'lengthMs': 3000,
      'dst': '/b.mp4',
    });
  });

  test('too_short surfaces as PlatformException code too_short', () async {
    answer((_) => throw PlatformException(code: 'too_short'));
    expect(
      () => VideoNative.trim(src: '/a', startMs: 0, lengthMs: 1000, dst: '/b'),
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'too_short'),
      ),
    );
  });

  test('durationMs and firstFrame pass through', () async {
    answer(
      (call) => switch (call.method) {
        'durationMs' => 4321,
        'firstFrame' => '/f.jpg',
        _ => null,
      },
    );
    expect(await VideoNative.durationMs('/a.mp4'), 4321);
    expect(await VideoNative.firstFrame('/a.mp4', '/f.jpg'), '/f.jpg');
    expect(calls.last.arguments, {'path': '/a.mp4', 'dst': '/f.jpg'});
  });

  test('audioLevel is null without an audio track', () async {
    answer((_) => null);
    expect(await VideoNative.audioLevel('/a.mp4'), isNull);
    answer((_) => {'rmsDb': -21.5, 'peakDb': -3.0});
    final level = await VideoNative.audioLevel('/a.mp4');
    expect(level!.rmsDb, -21.5);
    expect(level.peakDb, -3.0);
  });

  test('makeMovie sends each clip and the frame', () async {
    answer((_) => null);
    await VideoNative.makeMovie(
      clips: [
        (
          path: '/c1.mp4',
          labelPng: '/l1.png',
          labelX: 400,
          labelY: 1800,
          gainDb: 2.5,
        ),
      ],
      outroFramesDir: '/outro',
      width: 1080,
      height: 1920,
      keepSound: true,
      dst: '/m.mp4',
    );
    expect(calls.single.method, 'makeMovie');
    expect(calls.single.arguments, {
      'clips': [
        {
          'path': '/c1.mp4',
          'labelPng': '/l1.png',
          'labelX': 400,
          'labelY': 1800,
          'gainDb': 2.5,
        },
      ],
      'outroFramesDir': '/outro',
      'outroFps': 30,
      'width': 1080,
      'height': 1920,
      'keepSound': true,
      'dst': '/m.mp4',
    });
  });
}
