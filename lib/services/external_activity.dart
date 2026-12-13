import 'package:flutter/foundation.dart';

/// Counts screens outside the app the user opened from inside it (camera,
/// photo picker, cropper, share sheet, permission dialog). They send the
/// app to the background, so the vault checks this before locking.
class ExternalActivity {
  ExternalActivity._();

  static int _open = 0;

  /// Whether one is open now.
  static bool get active => _open > 0;

  /// Runs [action], which opens one, and counts it open until it returns.
  static Future<T> run<T>(Future<T> Function() action) async {
    _open++;
    try {
      return await action();
    } finally {
      _open--;
    }
  }

  @visibleForTesting
  static void reset() => _open = 0;
}
