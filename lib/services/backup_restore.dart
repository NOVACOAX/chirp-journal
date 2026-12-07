import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/models/user_model.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/database.dart';
import 'package:chirp_journal/services/drive_client.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/journal_import.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

final List<String> driveScopes = [
  'https://www.googleapis.com/auth/drive.file',
  'https://www.googleapis.com/auth/drive.appdata',
];

class GoogleAuthTokens {
  final String? accessToken;
  final String? idToken;
  final String? backupEmail;

  GoogleAuthTokens({this.accessToken, this.idToken, this.backupEmail});

  Map<String, dynamic> toMap() => {
    'accessToken': accessToken,
    'idToken': idToken,
    'backupEmail': backupEmail,
  };

  static GoogleAuthTokens fromMap(Map<String, dynamic> map) => GoogleAuthTokens(
    accessToken: map['accessToken'],
    idToken: map['idToken'],
    backupEmail: map['backupEmail'],
  );
}

final googleSignIn = GoogleSignIn(
  scopes: ['email', ...driveScopes],
  // Web client ID from google-services.json (client_type: 3) — required for Drive access tokens on Android.
  serverClientId:
      '894340920056-0g6nb99cte2me9nd7188qgcfpvngi88n.apps.googleusercontent.com',
);

Future<GoogleAuthTokens?> _signInAndGetTokens() async {
  try {
    final user = await googleSignIn.signIn();
    if (user == null) return null;

    final auth = await user.authentication;
    if (auth.accessToken == null) return null;

    return GoogleAuthTokens(
      accessToken: auth.accessToken!,
      idToken: auth.idToken,
      backupEmail: user.email,
    );
  } catch (e) {
    if (kDebugMode) {
      print('Google Sign-In error: $e');
    }
    Analytics.logError(errorMessage: 'Backup Google Sign-In error: $e');
    DialogHelper.errorSnackBar(
      body: "Google Sign-In failed. Please try again.",
    );
    return null;
  }
}

Future<GoogleAuthTokens?> _refreshAccessToken() async {
  try {
    final user = googleSignIn.currentUser;
    if (user == null) return _signInAndGetTokens();

    final auth = await user.authentication;
    if (auth.accessToken == null) return _signInAndGetTokens();

    return GoogleAuthTokens(
      accessToken: auth.accessToken!,
      idToken: auth.idToken,
      backupEmail: user.email,
    );
  } catch (e) {
    if (kDebugMode) {
      print('Token refresh failed: $e');
    }
    Analytics.logError(errorMessage: 'Token refresh failed: $e');
    return _signInAndGetTokens();
  }
}

Future<GoogleAuthTokens?> _getValidTokens() async {
  if (appData.value.gAccessToken == null) {
    final newTokens = await _signInAndGetTokens();
    if (newTokens != null) {
      AppData initialData = appData.value;
      initialData.gAccessToken = newTokens.accessToken;
      initialData.gIdToken = newTokens.idToken;
      initialData.backupEmail = newTokens.backupEmail;
      AppDataController().updateData(initialData);
    }

    return newTokens;
  }

  // * First attempt using the saved token
  final tokens = GoogleAuthTokens.fromMap(
    Map<String, dynamic>.from({
      'accessToken': appData.value.gAccessToken!,
      'idToken': appData.value.gIdToken,
      'backupEmail': appData.value.backupEmail,
    }),
  );
  final isTokenValid = await _testAccessToken(tokens.accessToken!);

  if (isTokenValid) return tokens;

  // * Try refreshing
  final refreshed = await _refreshAccessToken();
  if (refreshed != null) {
    AppData initialData = appData.value;
    initialData.gAccessToken = refreshed.accessToken;
    initialData.gIdToken = refreshed.idToken;
    initialData.backupEmail = refreshed.backupEmail;
    AppDataController().updateData(initialData);
    return refreshed;
  }

  // * If refresh failed, re-sign-in
  final newTokens = await _signInAndGetTokens();
  if (newTokens != null) {
    AppData initialData = appData.value;
    initialData.gAccessToken = newTokens.accessToken;
    initialData.gIdToken = newTokens.idToken;
    initialData.backupEmail = newTokens.backupEmail;
    AppDataController().updateData(initialData);
  }
  return newTokens;
}

Future<bool> _testAccessToken(String token) async {
  try {
    // * Lightweight test call to validate access token
    final uri = Uri.parse(
      'https://www.googleapis.com/oauth2/v1/tokeninfo?access_token=$token',
    );
    final response = await HttpClient().getUrl(uri).then((req) => req.close());
    return response.statusCode == 200;
  } catch (_) {
    return false;
  }
}

/// Called by [DriveClient] when Drive answers 401. Saves the new token so
/// the next backup starts with it.
Future<String?> _refreshAndStoreToken() async {
  final refreshed = await _refreshAccessToken();
  if (refreshed == null) return null;
  AppData initialData = appData.value;
  initialData.gAccessToken = refreshed.accessToken;
  initialData.gIdToken = refreshed.idToken;
  initialData.backupEmail = refreshed.backupEmail;
  AppDataController().updateData(initialData);
  return refreshed.accessToken;
}

DriveClient _driveClient(String accessToken) => DriveClient(
  client: http.Client(),
  accessToken: accessToken,
  refreshToken: _refreshAndStoreToken,
);

Future<bool> checkDrivePermission({bool requestIfMissing = true}) async {
  final GoogleSignInAccount? user = googleSignIn.currentUser;

  // * If no user is signed in, no scopes are granted
  if (user == null) {
    return false;
  }

  // * Web-specific: canAccessScopes is supported
  // try {
  //   final bool hasScopes = await googleSignIn.canAccessScopes(driveScopes);
  //   if (hasScopes) {
  //     return true;
  //   }
  // } catch (e) {
  //   // On mobile platforms, canAccessScopes might not exist / throw
  //   // We'll fallback to assuming scopes are present, because user is signed-in
  //   // (since on mobile, signIn already requested those scopes).
  //   // Note: this assumption may not always hold in all edge cases.
  // }

  if (requestIfMissing) {
    try {
      final bool granted = await googleSignIn.requestScopes(driveScopes);
      return granted;
    } catch (e) {
      if (kDebugMode) {
        print('Error requesting Drive scopes: $e');
      }
      Analytics.logError(errorMessage: 'Error requesting Drive scopes: $e');
      return false;
    }
  }

  // * If we reach here and didn't already have scopes, return false
  return false;
}

Future<void> backupEntries(bool value) async {
  UserModel initialData = userData.value;
  userData.value.driveBackup = value;
  initialData.driveBackup = value;

  await Database().updateUser(user: initialData);

  if (!value) return;

  final tokens = await _getValidTokens();

  if (tokens == null) {
    if (kDebugMode) {
      print('Could not obtain valid Google tokens. Backup aborted.');
    }
    Analytics.logError(
      errorMessage: 'Could not obtain valid Google tokens. Backup aborted.',
    );
    DialogHelper.errorSnackBar(
      body: "Google Sign-In failed. Please try again.",
    );
    return;
  }

  if (tokens.accessToken != null) {
    await doBackup(tokens.accessToken!);
  }
}

Future<void> requestBackup() async {
  if (!userData.value.driveBackup) {
    DialogHelper.errorSnackBar(
      body: "Enable Drive backup to perform a backup.",
    );
    return;
  }

  final tokens = await _getValidTokens();

  if (tokens == null) {
    if (kDebugMode) {
      print('Could not obtain valid Google tokens. Backup aborted.');
    }
    Analytics.logError(
      errorMessage: 'Could not obtain valid Google tokens. Backup aborted.',
    );
    DialogHelper.errorSnackBar(
      body: "Google Sign-In failed. Please try again.",
    );
    return;
  }

  if (tokens.accessToken != null) {
    await doBackup(tokens.accessToken!);
  }
}

Future<void> doBackup(String accessToken) async {
  AppData initialData = appData.value;
  if (initialData.performingRestore) {
    DialogHelper.errorSnackBar(
      body: "Please wait for restore to complete then try again.",
    );
    return;
  }
  initialData.performingBackup = true;
  AppDataController().updateData(initialData);

  final isTokenValid = await _testAccessToken(accessToken);
  if (!isTokenValid) {
    initialData.performingBackup = false;
    AppDataController().updateData(initialData);
    return;
  }
  if (kDebugMode) {
    print('Backup started');
  }
  final drive = _driveClient(accessToken);
  try {
    // * Only continue if there's a newer local update than the last drive
    // * backup, or media left over from a backup that didn't finish.
    final DateTime? lastLocal = appData.value.lastLocalUpdate;
    final DateTime? lastDrive = appData.value.lastDriveBackup;
    final bool pendingMedia =
        appData.value.addedMedia.isNotEmpty ||
        appData.value.deletedMedia.isNotEmpty;

    if (lastLocal == null && !pendingMedia) {
      if (kDebugMode) {
        print('No local update timestamp available. Skipping backup.');
      }
      DialogHelper.successSnackBar(body: "No local changes to back up.");
      return;
    }

    // * If we have a drive backup timestamp and the local update is NOT after it, skip.
    if (!pendingMedia &&
        lastDrive != null &&
        lastLocal != null &&
        !lastLocal.isAfter(lastDrive)) {
      if (kDebugMode) {
        print(
          'Local data not newer than last drive backup. lastLocal: $lastLocal, lastDrive: $lastDrive. Skipping backup.',
        );
      }
      DialogHelper.successSnackBar(body: "No changes since last backup.");
      return;
    }
    DialogHelper.successSnackBar(body: "Backup started.");

    File? jsonFile = await createJson();
    if (jsonFile == null) return;

    await drive.uploadFile(
      file: jsonFile,
      name: 'journal_entries_backup.json',
      mimeType: 'application/json',
    );
    AppData afterJson = appData.value;
    afterJson.lastDriveBackup = DateTime.now();
    AppDataController().updateData(afterJson);

    final failures = <DriveFailure>[];

    // * Media deleted locally: remove it from Drive. Paths that fail stay in
    // * the list for the next backup.
    final deletedDone = <String>{};
    for (final localPath in List<String>.from(appData.value.deletedMedia)) {
      final driveName = p.basename(localPath);
      try {
        for (final id in await drive.findAppDataFileIds(driveName)) {
          await drive.deleteFile(id);
        }
        deletedDone.add(localPath);
      } catch (e) {
        if (kDebugMode) {
          print('Failed to delete $driveName from Drive: $e');
        }
        Analytics.logError(
          errorMessage: 'Failed to delete $driveName from Drive: $e',
        );
      }
    }

    // * Media added locally: upload it. Paths that fail stay in the list.
    final addedDone = <String>{};
    for (final localPath in List<String>.from(appData.value.addedMedia)) {
      final fileToUpload = File(localPath);
      final driveName = p.basename(localPath);
      if (!await fileToUpload.exists()) {
        // * Deleted since it was added; nothing to upload.
        addedDone.add(localPath);
        continue;
      }
      try {
        await drive.uploadFile(
          file: fileToUpload,
          name: driveName,
          mimeType: AppFunctions().getMimeTypeForFile(driveName),
        );
        addedDone.add(localPath);
      } catch (e) {
        failures.add(DriveFailure(driveName, describeDriveError(e)));
        Analytics.logError(
          errorMessage: 'Error uploading added media $driveName: $e',
        );
      }
    }

    // * Remove only what was handled: media added while the backup ran
    // * stays queued.
    AppData afterMedia = appData.value;
    afterMedia.deletedMedia = afterMedia.deletedMedia
        .where((path) => !deletedDone.contains(path))
        .toList();
    afterMedia.addedMedia = afterMedia.addedMedia
        .where((path) => !addedDone.contains(path))
        .toList();
    AppDataController().updateData(afterMedia);

    if (failures.isEmpty) {
      DialogHelper.successSnackBar(body: "Backup completed successfully.");
    } else {
      DialogHelper.showFileFailures(
        title: 'Some files were not backed up',
        message: 'They will be tried again at the next backup.',
        failures: [for (final f in failures) (name: f.name, reason: f.reason)],
      );
    }
  } catch (e) {
    if (kDebugMode) {
      print('Error during backup operation: $e');
    }
    Analytics.logError(errorMessage: 'Backup failed in doBackup: $e');
    DialogHelper.errorSnackBar(body: "Backup failed: ${describeDriveError(e)}");
  } finally {
    drive.close();
    AppData done = appData.value;
    done.performingBackup = false;
    AppDataController().updateData(done);
  }
}

/// Deletes every file currently stored in the Google Drive `appDataFolder`.
/// Returns `true` if the loop completed without throwing; failure of individual
/// deletes is logged but does not stop the process.
Future<bool> clearAppDataFolder(String accessToken) async {
  final drive = _driveClient(accessToken);
  try {
    final files = await drive.listAppDataFiles();

    if (kDebugMode) {
      print('Clearing ${files.length} file(s) from appDataFolder');
    }

    for (final file in files) {
      try {
        await drive.deleteFile(file.id);
      } catch (e) {
        Analytics.logError(
          errorMessage: 'clearAppDataFolder delete error for ${file.id}: $e',
        );
        // continue to next file rather than aborting everything
      }
    }
    return true;
  } catch (e) {
    if (kDebugMode) {
      print('Error clearing appDataFolder: $e');
    }
    Analytics.logError(errorMessage: 'Error clearing appDataFolder: $e');
    return false;
  } finally {
    drive.close();
  }
}

Future<File?> createJson() async {
  try {
    File? jsonFile;
    // * Read the box, not journalEntriesList: the backup keeps tombstones
    // * (no content, just id and dates) so deletions survive a restore.
    List<Map<String, dynamic>> journalEntries = journalBox.values
        .map((journalEntry) => journalEntry.toJson())
        .toList();

    // * Encode the list to JSON
    String jsonString = jsonEncode(journalEntries);

    // * Create a JSON file
    Directory directory = await getApplicationDocumentsDirectory();
    String path = '${directory.path}/journal_entries.json';

    // * Write the JSON string to the file
    jsonFile = File(path);
    await jsonFile.writeAsString(jsonString);

    return jsonFile;
  } catch (e) {
    if (kDebugMode) {
      print('Error creating JSON file: $e');
    }
    DialogHelper.errorSnackBar(body: "Failed to create backup file: $e");
    Analytics.logError(
      errorMessage: "Error creating JSON file in backup_restore.dart: $e",
    );
    return null;
  }
}

Future<bool> compareJsonFiles(String path1, String path2) async {
  try {
    String jsonString1 = await File(path1).readAsString();
    String jsonString2 = await File(path2).readAsString();

    Map<String, dynamic> jsonMap1 = jsonDecode(jsonString1);
    Map<String, dynamic> jsonMap2 = jsonDecode(jsonString2);

    if (jsonMap1 == jsonMap2) return true;

    return false;
  } catch (e) {
    if (kDebugMode) {
      print("Error comparing JSON files: $e");
    }
    Analytics.logError(
      errorMessage: "Error comparing JSON files in backup_restore.dart: $e",
    );
    return false;
  }
}

Future<bool> requestRestore() async {
  if (!userData.value.driveBackup) {
    DialogHelper.errorSnackBar(
      body: "Enable Drive backup to perform a restore.",
    );
    return false;
  }

  final tokens = await _getValidTokens();

  if (tokens == null) {
    if (kDebugMode) {
      print('Could not obtain valid Google tokens. Backup aborted.');
    }
    Analytics.logError(
      errorMessage: 'Could not obtain valid Google tokens. Backup aborted.',
    );
    DialogHelper.errorSnackBar(
      body: "Google Sign-In failed. Please try again.",
    );
    return false;
  }

  if (tokens.accessToken != null) {
    bool result = await restoreAllBackups(tokens.accessToken!);
    return result;
  }
  return false;
}

/// Restores all files from Google Drive appDataFolder.
/// - Media files are restored to phone storage using saveFile().
/// - The JSON file is processed and entries added to the the current journal list.
///
/// Returns `true` when every file was restored.
Future<bool> restoreAllBackups(String accessToken) async {
  AppData initialData = appData.value;
  if (initialData.performingBackup) {
    DialogHelper.errorSnackBar(
      body: "Please wait for backup to complete then try again.",
    );
    return false;
  }
  initialData.performingRestore = true;
  AppDataController().updateData(initialData);

  final drive = _driveClient(accessToken);
  final failures = <DriveFailure>[];
  // * saveFile() queues every file it writes for upload. Restored files are
  // * already on Drive, so they are taken off that queue at the end.
  final restoredPaths = <String>{};
  try {
    // TODO: Pause UI interactions during restore, as it can cause issues if user tries to edit entries while we're restoring and saving entries in the background. Maybe a simple "Restoring, please wait..." dialog that blocks interaction until restore is done.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => DialogHelper.successSnackBar(body: "Restore started."),
    );

    // * List every file in appDataFolder (paginated).
    final List<DriveFile> files = await drive.listAppDataFiles();

    // * Restore the journal JSON last, after its media is on disk.
    files.sort((a, b) {
      final aJson = a.name.endsWith('.json') ? 1 : 0;
      final bJson = b.name.endsWith('.json') ? 1 : 0;
      return aJson - bJson;
    });

    final restoreDir = Directory(
      p.join((await getTemporaryDirectory()).path, 'drive_restore'),
    );

    for (final file in files) {
      if (kDebugMode) {
        print('Restoring file: ${file.name} (mime: ${file.mimeType})');
      }

      // * Streamed to a temp file (never held in memory), verified, then
      // * copied into place.
      final tempFile = File(p.join(restoreDir.path, p.basename(file.name)));
      try {
        await drive.downloadFile(file, tempFile);
      } catch (e) {
        failures.add(DriveFailure(file.name, describeDriveError(e)));
        Analytics.logError(
          errorMessage: 'Restore download failed for ${file.name}: $e',
        );
        continue;
      }

      try {
        if (file.name.endsWith('.json')) {
          final List<JournalModel> entryList = [];
          final journalJson = utf8.decode(await tempFile.readAsBytes());
          final journalList = jsonDecode(journalJson) as List<dynamic>;

          for (var journalData in journalList) {
            final entry = chirpEntryFromJson(journalData);
            if (entry != null) entryList.add(entry);
          }

          if (entryList.isNotEmpty) {
            await JournalEntriesController.instance.saveEntriesToLocalStorage(
              entriesToMerge(
                imported: entryList,
                existingIds: JournalEntriesController.instance.allEntryIds,
              ),
            );
          } else {
            failures.add(
              DriveFailure(file.name, 'No entries could be read from it.'),
            );
          }
          continue;
        }

        final type = AppFunctions().determineFileType(
          file.name,
          file.mimeType ?? '',
        );
        final savedPath = await AppFunctions().saveFile(
          isOnline: false,
          file: tempFile,
          name: file.name,
          type: type,
        );
        if (savedPath != null) restoredPaths.add(savedPath);
        if (savedPath == null) {
          failures.add(
            DriveFailure(file.name, 'Could not be saved on this phone.'),
          );
        }
      } catch (e) {
        failures.add(DriveFailure(file.name, describeDriveError(e)));
        Analytics.logError(errorMessage: 'Restore failed for ${file.name}: $e');
      } finally {
        if (await tempFile.exists()) await tempFile.delete();
      }
    }
  } catch (e) {
    DialogHelper.hideLoading();
    if (kDebugMode) {
      print('Error during restoreAllBackups: $e');
    }
    Analytics.logError(errorMessage: 'Error during restoreAllBackups: $e');
    DialogHelper.errorSnackBar(
      body: "Restore failed: ${describeDriveError(e)}",
    );
    return false;
  } finally {
    drive.close();
    AppData done = appData.value;
    done.addedMedia = done.addedMedia
        .where((path) => !restoredPaths.contains(path))
        .toList();
    done.performingRestore = false;
    AppDataController().updateData(done);
  }

  DialogHelper.hideLoading();
  if (failures.isEmpty) {
    DialogHelper.successSnackBar(body: "Restore completed successfully.");
    return true;
  }
  DialogHelper.showFileFailures(
    title: 'Some files were not restored',
    message:
        'Everything else was restored. Try the restore again to '
        'retry these files.',
    failures: [for (final f in failures) (name: f.name, reason: f.reason)],
  );
  return false;
}
