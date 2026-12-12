import 'package:chirp_journal/widgets/clips/movie_overlays.dart';
import 'package:flutter/services.dart';

/// Video work done by the phone's own APIs (Media3 Transformer on Android,
/// AVFoundation on iOS) over the `chirp/video` channel. Failures come back
/// as [PlatformException]s with the codes `too_short`, `failed` or
/// `cancelled`.
abstract final class VideoNative {
  static const _channel = MethodChannel('chirp/video');
  static const _progress = EventChannel('chirp/video/progress');

  /// Length of the video at [path].
  static Future<int> durationMs(String path) async =>
      await _channel.invokeMethod<int>('durationMs', {'path': path}) ?? 0;

  /// Cuts [lengthMs] from [startMs] of [src] into [dst]: H.264/AAC MP4, no
  /// bigger than 1080p. `too_short` when [src] is under a second.
  static Future<void> trim({
    required String src,
    required int startMs,
    required int lengthMs,
    required String dst,
  }) => _channel.invokeMethod<void>('trim', {
    'src': src,
    'startMs': startMs,
    'lengthMs': lengthMs,
    'dst': dst,
  });

  /// Writes the first frame of [path] as a JPEG at [dst]; returns [dst].
  static Future<String> firstFrame(String path, String dst) async =>
      await _channel.invokeMethod<String>('firstFrame', {
        'path': path,
        'dst': dst,
      }) ??
      dst;

  /// The picture size of [path] as shown (rotation applied), or null.
  static Future<({int width, int height})?> videoSize(String path) async {
    final size = await _channel.invokeMapMethod<String, Object?>('videoSize', {
      'path': path,
    });
    if (size == null) return null;
    return (
      width: (size['width']! as num).toInt(),
      height: (size['height']! as num).toInt(),
    );
  }

  /// The loudness of [path]'s sound in dBFS, or null when it has none.
  static Future<({double rmsDb, double peakDb})?> audioLevel(
    String path,
  ) async {
    final level = await _channel.invokeMapMethod<String, Object?>(
      'audioLevel',
      {'path': path},
    );
    if (level == null) return null;
    return (
      rmsDb: (level['rmsDb']! as num).toDouble(),
      peakDb: (level['peakDb']! as num).toDouble(),
    );
  }

  /// Joins [clips] in order with hard cuts, each fitted into [width] ×
  /// [height] with black bars, its date PNG drawn with its top-left corner
  /// at (labelX, labelY) in the frame and its sound
  /// moved by its gain, then the outro frames in [outroFramesDir]
  /// (`0000.png`, `0001.png`, … at [outroFps]). Progress on [progress].
  static Future<void> makeMovie({
    required List<
      ({String path, String labelPng, int labelX, int labelY, double gainDb})
    >
    clips,
    required String outroFramesDir,
    required int width,
    required int height,
    required bool keepSound,
    required String dst,
  }) => _channel.invokeMethod<void>('makeMovie', {
    'clips': [
      for (final c in clips)
        {
          'path': c.path,
          'labelPng': c.labelPng,
          'labelX': c.labelX,
          'labelY': c.labelY,
          'gainDb': c.gainDb,
        },
    ],
    'outroFramesDir': outroFramesDir,
    'outroFps': outroFps,
    'width': width,
    'height': height,
    'keepSound': keepSound,
    'dst': dst,
  });

  /// 0 → 1 while [makeMovie] runs.
  static Stream<double> get progress =>
      _progress.receiveBroadcastStream().map((v) => (v as num).toDouble());

  /// Stops a running [makeMovie] or [trim]; it fails with `cancelled`.
  static Future<void> cancel() => _channel.invokeMethod<void>('cancel');
}
