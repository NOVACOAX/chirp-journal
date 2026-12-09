import 'package:flutter/services.dart';
import 'package:local_auth/error_codes.dart' as auth_error;
import 'package:local_auth/local_auth.dart';

/// How asking for the device's lock went.
enum PrivateAuthResult {
  /// The user unlocked.
  ok,

  /// The user backed out, or the check failed.
  cancelled,

  /// The device has no screen lock or biometrics to ask for.
  noDeviceLock,
}

/// Asks for a fingerprint or the device PIN before private entries show.
///
/// Unlike `PerformAppAuthentication`, this never closes the app: a refusal
/// only keeps the private entries hidden. [auth] is for tests.
Future<PrivateAuthResult> authenticatePrivate({
  LocalAuthentication? auth,
}) async {
  final localAuth = auth ?? LocalAuthentication();
  try {
    if (!await localAuth.isDeviceSupported()) {
      return PrivateAuthResult.noDeviceLock;
    }
    final ok = await localAuth.authenticate(
      localizedReason: 'Unlock your private entries',
      options: const AuthenticationOptions(
        biometricOnly: false,
        stickyAuth: true,
        useErrorDialogs: true,
      ),
    );
    return ok ? PrivateAuthResult.ok : PrivateAuthResult.cancelled;
  } on PlatformException catch (e) {
    const noLock = {
      auth_error.passcodeNotSet,
      auth_error.notEnrolled,
      auth_error.notAvailable,
    };
    return noLock.contains(e.code)
        ? PrivateAuthResult.noDeviceLock
        : PrivateAuthResult.cancelled;
  }
}
