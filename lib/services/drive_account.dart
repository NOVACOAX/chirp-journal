import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/user_model.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/database.dart';
import 'package:chirp_journal/services/drive_client.dart';
import 'package:chirp_journal/services/sync/drive_sync_backend.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

final List<String> driveScopes = [
  'https://www.googleapis.com/auth/drive.file',
  'https://www.googleapis.com/auth/drive.appdata',
];

class GoogleAuthTokens {
  final String? accessToken;
  final String? idToken;
  final String? backupEmail;

  GoogleAuthTokens({this.accessToken, this.idToken, this.backupEmail});
}

final googleSignIn = GoogleSignIn(
  // * Drive scopes only: both platforms ask for email anyway. On iOS
  // * requestScopes compares scopes as plain strings, and Google grants
  // * 'email' back as '.../auth/userinfo.email', so asking for 'email' showed
  // * Google's screen again and then reported Drive access as refused.
  scopes: driveScopes,
  // Web client ID from google-services.json (client_type: 3) — required for Drive access tokens on Android.
  serverClientId:
      '894340920056-0g6nb99cte2me9nd7188qgcfpvngi88n.apps.googleusercontent.com',
);

/// Why Drive can't be used right now.
class DriveUnavailable implements Exception {
  DriveUnavailable(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The signed-in Google account with Drive access. With [interactive] it
/// may show Google's sign-in and consent screens; otherwise it only uses an
/// account already signed in on this phone.
Future<GoogleSignInAccount> _driveAccount({required bool interactive}) async {
  GoogleSignInAccount? account = googleSignIn.currentUser;
  try {
    account ??= await googleSignIn.signInSilently();
    if (account == null && interactive) account = await googleSignIn.signIn();
  } catch (e) {
    if (kDebugMode) print('Google sign-in failed: $e');
    Analytics.logError(errorMessage: 'Drive Google sign-in failed: $e');
  }
  if (account == null) {
    throw DriveUnavailable('Sign in to Google to sync with Drive.');
  }
  if (interactive) {
    final granted = await googleSignIn.requestScopes(driveScopes);
    if (!granted) throw DriveUnavailable('Drive access was not allowed.');
  }
  if (appData.value.backupEmail != account.email) {
    final AppData data = appData.value;
    data.backupEmail = account.email;
    AppDataController().updateData(data);
  }
  return account;
}

/// A [DriveClient] for the signed-in account. Its token is refreshed through
/// Google sign-in when Drive answers 401.
Future<DriveClient> openDriveClient({required bool interactive}) async {
  final account = await _driveAccount(interactive: interactive);
  final token = (await account.authentication).accessToken;
  if (token == null) {
    throw DriveUnavailable('Google did not grant Drive access. Sign in again.');
  }
  return DriveClient(
    client: http.Client(),
    accessToken: token,
    refreshToken: () async {
      await account.clearAuthCache();
      return (await account.authentication).accessToken;
    },
  );
}

/// A [DriveSyncBackend] for the signed-in Google account, once its Drive
/// folder is known to be the journal of the Chirp account [uid]. If another
/// Chirp account owns the folder, signs out of Google, so the next sign-in
/// can pick a different Google account, and throws [DriveUnavailable].
Future<DriveSyncBackend> openDriveBackend(
  String uid, {
  required bool interactive,
}) async {
  final backend = DriveSyncBackend(
    await openDriveClient(interactive: interactive),
  );
  try {
    await backend.claim(uid);
    return backend;
  } on DriveOwnedByOther catch (e) {
    await backend.close();
    await signOutOfDrive();
    throw DriveUnavailable(e.toString());
  } catch (_) {
    await backend.close();
    rethrow;
  }
}

/// Forgets the Google account used for Drive, so the next Chirp account to
/// sign in on this phone doesn't sync with it unasked.
Future<void> signOutOfDrive() async {
  try {
    await googleSignIn.signOut();
  } catch (e) {
    if (kDebugMode) print('Google sign-out failed: $e');
  }
}

/// Turns Drive sync on or off for this account. Turning it on signs in to
/// Google (with consent if needed) first; it stays off if that fails.
/// Returns whether Drive sync is on afterwards.
Future<bool> setDriveSync(bool enabled) async {
  if (enabled) {
    final uid = userData.value.id;
    if (uid == null) throw DriveUnavailable('Sign in to Chirp first.');
    try {
      final backend = await openDriveBackend(uid, interactive: true);
      await backend.close();
    } on DriveUnavailable {
      rethrow;
    } catch (e) {
      throw DriveUnavailable('Could not reach Google Drive: $e');
    }
  }
  final UserModel user = userData.value;
  user.driveBackup = enabled;
  userData.refresh();
  await Database().updateUser(user: user);
  return enabled;
}
