import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

/// The camera without the "Use Photo" / "Use Video" step.
///
/// On iPhones `chirp/camera` (`CameraChannel.swift`) shows Apple's camera
/// under Chirp's own buttons and hands the shot straight back. Everywhere
/// else (Android, iPads, no camera) this is the phone's own camera, whose
/// confirm step can't be switched off.
class QuickCamera {
  QuickCamera._();

  static const _channel = MethodChannel('chirp/camera');

  /// A photo in a temporary file, or null when cancelled.
  static Future<XFile?> photo() => _capture(
    'photo',
    orElse: () =>
        ImagePicker().pickImage(source: ImageSource.camera, imageQuality: 90),
  );

  /// A video of at most [maxDuration] in a temporary file, or null when
  /// cancelled.
  static Future<XFile?> video({required Duration maxDuration}) => _capture(
    'video',
    args: {'maxSeconds': maxDuration.inSeconds},
    orElse: () => ImagePicker().pickVideo(
      source: ImageSource.camera,
      maxDuration: maxDuration,
    ),
  );

  static Future<XFile?> _capture(
    String method, {
    Map<String, Object>? args,
    required Future<XFile?> Function() orElse,
  }) async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return orElse();
    try {
      final path = await _channel.invokeMethod<String>(method, args);
      return path == null ? null : XFile(path);
    } on MissingPluginException {
      // * An iPad, or no camera to show.
      return orElse();
    }
  }
}
