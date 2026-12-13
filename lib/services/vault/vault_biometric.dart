import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The phone's copy of the vault key, behind a fingerprint or face, was
/// destroyed (a new fingerprint or face was added). The PIN still works.
class VaultBiometricInvalidated implements Exception {
  const VaultBiometricInvalidated();
}

/// `chirp/vault` (`VaultChannel.kt` / `VaultChannel.swift`): a copy of the
/// vault key wrapped by a hardware key that needs a strong biometric for
/// every use, with no fallback to the phone's PIN; and hiding the app's
/// picture in the recents screen while the vault is open. Every call
/// fails quietly on a phone without the channel.
class VaultBiometric {
  static const _channel = MethodChannel('chirp/vault');

  /// Whether a strong fingerprint or face is set up on this phone.
  static Future<bool> available() async {
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } on PlatformException catch (e) {
      debugPrint('Vault fingerprint check failed: $e');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Shows the prompt, then keeps [key] behind it for account [uid].
  /// False when cancelled or not possible.
  static Future<bool> enable(String uid, List<int> key) async {
    try {
      return await _channel.invokeMethod<bool>('enable', {
            'uid': uid,
            'key': Uint8List.fromList(key),
          }) ??
          false;
    } on PlatformException catch (e) {
      debugPrint('Could not turn on vault fingerprint: $e');
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Shows the prompt and returns the vault key, or null when cancelled.
  /// Throws [VaultBiometricInvalidated] when the copy was destroyed.
  static Future<List<int>?> unlock(String uid) async {
    try {
      final bytes = await _channel.invokeMethod<Uint8List>('unlock', {
        'uid': uid,
      });
      return bytes == null ? null : List<int>.of(bytes);
    } on PlatformException catch (e) {
      if (e.code == 'invalidated') throw const VaultBiometricInvalidated();
      debugPrint('Vault fingerprint unlock failed: $e');
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Deletes account [uid]'s copy and its hardware key.
  static Future<void> disable(String uid) async {
    try {
      await _channel.invokeMethod<void>('disable', {'uid': uid});
    } on PlatformException catch (e) {
      debugPrint('Could not delete the vault fingerprint copy: $e');
    } on MissingPluginException {
      return;
    }
  }

  /// Blanks the app's recents picture while [on].
  static Future<void> setSecure(bool on) async {
    try {
      await _channel.invokeMethod<void>('setSecure', {'on': on});
    } on PlatformException catch (e) {
      debugPrint('Could not set the recents picture: $e');
    } on MissingPluginException {
      return;
    }
  }
}
