import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/models/user_model.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/database.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/journal_import.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:google_sign_in/google_sign_in.dart';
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
  try {
    // * Only continue if there's a newer local update than the last drive backup.
    final DateTime? lastLocal = appData.value.lastLocalUpdate;
    final DateTime? lastDrive = appData.value.lastDriveBackup;

    if (lastLocal == null) {
      if (kDebugMode) {
        print('No local update timestamp available. Skipping backup.');
      }
      DialogHelper.successSnackBar(body: "No local changes to back up.");

      initialData.performingBackup = false;
      AppDataController().updateData(initialData);
      return;
    }

    // * If we have a drive backup timestamp and the local update is NOT after it, skip.
    if (lastDrive != null && !lastLocal.isAfter(lastDrive)) {
      if (kDebugMode) {
        print(
          'Local data not newer than last drive backup. lastLocal: $lastLocal, lastDrive: $lastDrive. Skipping backup.',
        );
      }
      DialogHelper.successSnackBar(body: "No changes since last backup.");
      initialData.performingBackup = false;
      AppDataController().updateData(initialData);
      return;
    }
    DialogHelper.successSnackBar(body: "Backup started.");

    File? jsonFile = await createJson();

    if (jsonFile == null) {
      initialData.performingBackup = false;
      AppDataController().updateData(initialData);
      return;
    }

    final jsonUploadResult = await uploadOrUpdateResumable(
      accessToken: accessToken,
      fileToUpload: jsonFile,
      driveFileName: 'journal_entries_backup.json',
    );

    if (jsonUploadResult == null) {
      throw Exception('JSON file upload failed.');
    } else {
      if (kDebugMode) {
        print(
          'JSON file uploaded/updated. File ID: ${jsonUploadResult['id']}, Modified Time: ${jsonUploadResult['modifiedTime']}',
        );
      }
      AppData initialData = appData.value;
      initialData.lastDriveBackup = DateTime.now();
      AppDataController().updateData(initialData);
    }

    // * Handle deleted media (if any)
    try {
      final List<String> deletedRaw = appData.value.deletedMedia;
      if (kDebugMode) {
        print('Processing deleted media: $deletedRaw');
      }

      if (deletedRaw.isNotEmpty) {
        final httpClient = HttpClient();

        for (final localPath in deletedRaw) {
          final driveName = localPath.split(Platform.pathSeparator).last;

          try {
            // * Query Drive appDataFolder for files with this name
            final queryUri = Uri(
              scheme: 'https',
              host: 'www.googleapis.com',
              path: '/drive/v3/files',
              queryParameters: {
                'q':
                    "name = '$driveName' and 'appDataFolder' in parents and trashed = false",
                'fields': 'files(id, name)',
                'spaces': 'appDataFolder',
              },
            );

            final queryReq = await httpClient.getUrl(queryUri);
            queryReq.headers.set(
              HttpHeaders.authorizationHeader,
              'Bearer $accessToken',
            );
            final queryResp = await queryReq.close();

            if (queryResp.statusCode != 200) {
              if (kDebugMode) {
                final body = await queryResp.transform(utf8.decoder).join();
                print(
                  'Failed to list files for deletion (name: $driveName): ${queryResp.statusCode} Body: $body',
                );
              }
              Analytics.logError(
                errorMessage:
                    'Failed to list files for deletion (name: $driveName): ${queryResp.statusCode}',
              );
              continue;
            }

            final queryBody = await queryResp.transform(utf8.decoder).join();
            final queryJson = jsonDecode(queryBody) as Map<String, dynamic>;
            final List files = queryJson['files'] as List? ?? [];

            if (files.isEmpty) {
              if (kDebugMode) {
                print(
                  'No matching appData file found for local path: $localPath',
                );
              }
              continue;
            }

            // * Delete all matched files (there could be duplicates)
            for (final fileMeta in files) {
              final fileId =
                  (fileMeta as Map<String, dynamic>)['id'] as String?;
              if (fileId == null) continue;
              try {
                await deleteGDriveAppDataFile(
                  accessToken: accessToken,
                  fileId: fileId,
                );
                if (kDebugMode) {
                  print('Deleted appData file (name: $driveName) id: $fileId');
                }
              } catch (e) {
                if (kDebugMode) {
                  print('Failed to delete appData file $fileId: $e');
                }
                Analytics.logError(
                  errorMessage: 'Failed to delete appData file $fileId: $e',
                );
              }
            }
          } catch (e) {
            if (kDebugMode) {
              print('Error deleting appData for local path $localPath: $e');
            }
            Analytics.logError(
              errorMessage:
                  'Error deleting appData for local path $localPath: $e',
            );
          }
        }

        // * Clear deletedMedia if we processed any
        AppData initialData = appData.value;
        initialData.deletedMedia = [];
        AppDataController().updateData(initialData);
      }
    } catch (e) {
      if (kDebugMode) {
        print('Error processing deletedMedia: $e');
      }
      Analytics.logError(errorMessage: 'Error processing deletedMedia: $e');
    }

    // * Handle added media (if any)
    try {
      final List<String> failedUploadFiles = [];
      final List<String> addedRaw = List<String>.from(appData.value.addedMedia);
      if (kDebugMode) {
        print('Processing added media: ${appData.value.addedMedia}');
      }

      for (final localPath in addedRaw) {
        final fileToUpload = File(localPath);
        final driveName = localPath.split(Platform.pathSeparator).last;

        if (kDebugMode) {
          print('Preparing to upload added media: $localPath as $driveName');
        }

        if (!await fileToUpload.exists()) {
          if (kDebugMode) {
            print('Added media file does not exist, skipping: $localPath');
          }
          continue;
        }

        try {
          final uploadResult = await uploadOrUpdateResumable(
            accessToken: accessToken,
            fileToUpload: fileToUpload,
            driveFileName: driveName,
          );

          if (uploadResult == null) {
            if (kDebugMode) {
              print('Failed to upload added media: $driveName');
            }
            Analytics.logError(
              errorMessage: 'Failed to upload added media: $driveName',
            );
            failedUploadFiles.add(localPath);
          } else {
            if (kDebugMode) {
              print('Uploaded media: $driveName -> ${uploadResult['id']}');
            }
          }
        } catch (e) {
          if (kDebugMode) {
            print('Error uploading added media $driveName: $e');
          }
          Analytics.logError(
            errorMessage: 'Error uploading added media $driveName: $e',
          );
        }
      }

      AppData initialData = appData.value;
      if (failedUploadFiles.isEmpty) {
        initialData.addedMedia = [];
      } else {
        initialData.addedMedia = failedUploadFiles;
      }
      AppDataController().updateData(initialData);
    } catch (e) {
      if (kDebugMode) {
        print('Error processing addedMedia: $e');
      }
      Analytics.logError(errorMessage: 'Error processing addedMedia: $e');
    }

    initialData.performingBackup = false;
    AppDataController().updateData(initialData);
    DialogHelper.successSnackBar(body: "Backup completed successfully.");
    return;
  } catch (e) {
    if (kDebugMode) {
      print('Error during backup operation: $e');
    }
    Analytics.logError(errorMessage: 'Backup failed in doBackup: $e');
    DialogHelper.errorSnackBar(body: "Backup failed: $e");
  }

  initialData.performingBackup = false;
  AppDataController().updateData(initialData);
  return;
}

/// Deletes every file currently stored in the Google Drive `appDataFolder`.
/// Returns `true` if the loop completed without throwing; failure of individual
/// deletes is logged but does not stop the process.
Future<bool> clearAppDataFolder(String accessToken) async {
  try {
    final files = await listDriveAppDataFiles(accessToken);

    if (kDebugMode) {
      print('Clearing ${files.length} file(s) from appDataFolder');
    }

    for (final file in files) {
      final id = file['id'] as String?;
      if (id == null) continue;

      try {
        await deleteGDriveAppDataFile(accessToken: accessToken, fileId: id);
        if (kDebugMode) {
          print('Deleted appData file id: $id');
        }
      } catch (e) {
        if (kDebugMode) {
          print('Failed to delete appData file $id: $e');
        }
        Analytics.logError(
          errorMessage: 'clearAppDataFolder delete error for $id: $e',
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

// * return metadata for every file currently in the appDataFolder.
Future<List<Map<String, dynamic>>> listDriveAppDataFiles(
  String accessToken,
) async {
  final client = HttpClient();
  final files = <Map<String, dynamic>>[];
  String? pageToken;
  try {
    // * Drive returns one page at a time; follow nextPageToken to the end.
    do {
      final uri = Uri.https('www.googleapis.com', '/drive/v3/files', {
        'spaces': 'appDataFolder',
        'fields': 'nextPageToken,files(id,name,mimeType,modifiedTime)',
        'pageSize': '1000',
        if (pageToken != null) 'pageToken': pageToken,
      });

      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');
      final resp = await req.close();
      final body = await resp.transform(utf8.decoder).join();

      if (resp.statusCode != 200) {
        throw Exception('Failed to list files: ${resp.statusCode} $body');
      }

      final json = jsonDecode(body) as Map<String, dynamic>;
      files.addAll(
        (json['files'] as List? ?? const []).cast<Map<String, dynamic>>(),
      );
      pageToken = json['nextPageToken'] as String?;
    } while (pageToken != null);
  } finally {
    client.close();
  }
  return files;
}

//* Uploads (or updates) a file to Google Drive's appDataFolder using a resumable upload.
Future<Map<String, dynamic>?> uploadOrUpdateResumable({
  required String accessToken,
  required File fileToUpload,
  required String driveFileName,
}) async {
  try {
    final httpClient = HttpClient();

    // * 1. Search for the file in appDataFolder
    final queryUri = Uri(
      scheme: 'https',
      host: 'www.googleapis.com',
      path: '/drive/v3/files',
      queryParameters: {
        'q':
            "name = '$driveFileName' and 'appDataFolder' in parents and trashed = false",
        'fields': 'files(id, name, modifiedTime,capabilities)',
        'spaces': 'appDataFolder',
      },
    );
    final queryReq = await httpClient.getUrl(queryUri);
    queryReq.headers.set(
      HttpHeaders.authorizationHeader,
      'Bearer $accessToken',
    );
    final queryResp = await queryReq.close();

    if (queryResp.statusCode != 200) {
      throw Exception('Failed to list files: ${queryResp.statusCode}');
    }
    final queryBody = await queryResp.transform(utf8.decoder).join();
    final queryJson = jsonDecode(queryBody) as Map<String, dynamic>;
    final List files = queryJson['files'] as List;

    String? existingFileId;
    // ignore: unused_local_variable
    String? existingModifiedTime;
    // ignore: unused_local_variable
    Map<String, dynamic>? existingCapabilities;

    if (files.isNotEmpty) {
      final fileMeta = files.first as Map<String, dynamic>;
      existingFileId = fileMeta['id'] as String?;
      existingModifiedTime = fileMeta['modifiedTime'] as String?;
      existingCapabilities = fileMeta['capabilities'] as Map<String, dynamic>?;
    }

    if (kDebugMode) {
      // print('Files found: ${files.length}');
      print('Existing file Id: $existingFileId');
      // print('Modified Time: $existingModifiedTime');
      // print('capabilities: ${existingCapabilities.toString()}');
    }

    // * 2. Prepare metadata
    final metadata = <String, Object>{'name': driveFileName};
    if (existingFileId == null) {
      // * only specify parent when creating a new file
      metadata['parents'] = ['appDataFolder'];
    }

    // * 3. Determine MIME type based on file extension
    final mimeType = AppFunctions().getMimeTypeForFile(driveFileName);
    if (kDebugMode) {
      print('Uploading $driveFileName with MIME type: $mimeType');
    }

    // * 4. Initiate resumable upload session
    // If updating: use PATCH + fileId, otherwise POST.
    final uploadUrl = existingFileId != null
        ? Uri.parse(
            'https://www.googleapis.com/upload/drive/v3/files/$existingFileId?uploadType=resumable',
          )
        : Uri.parse(
            'https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable',
          );

    final initReq = existingFileId != null
        ? await httpClient.patchUrl(uploadUrl)
        : await httpClient.postUrl(uploadUrl);

    initReq.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer $accessToken')
      ..set(HttpHeaders.contentTypeHeader, 'application/json; charset=UTF-8')
      ..set('X-Upload-Content-Type', 'application/json') // or inferred mime
      ..set('X-Upload-Content-Length', '${await fileToUpload.length()}');
    initReq.write(jsonEncode(metadata));
    final initResp = await initReq.close();

    if (initResp.statusCode != 200 && initResp.statusCode != 201) {
      if (kDebugMode) {
        print('Failed to initiate resumable session: ${initResp.statusCode}');
      }
      Analytics.logError(
        errorMessage:
            'Failed to initiate resumable upload session: ${initResp.statusCode} | ${await initResp.transform(utf8.decoder).join()}',
      );
    }

    final sessionUri = initResp.headers.value('location');
    if (sessionUri == null) {
      if (kDebugMode) {
        print('No upload session URI returned');
      }
      Analytics.logError(
        errorMessage: 'No upload session URI returned from Drive API',
      );
      throw Exception('No upload session URI returned');
    }

    // * 5. Upload the file data in one PUT
    final putUri = Uri.parse(sessionUri);
    final putReq = await httpClient.putUrl(putUri);
    putReq.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer $accessToken')
      ..set(HttpHeaders.contentTypeHeader, mimeType);

    // * Stream the file instead of reading it fully into memory.
    putReq.contentLength = await fileToUpload.length();
    await putReq.addStream(fileToUpload.openRead());
    final putResp = await putReq.close();

    // * Handle resumable response
    if (putResp.statusCode == 200 || putResp.statusCode == 201) {
      // * Success: read response body (metadata)
      final respBody = await putResp.transform(utf8.decoder).join();
      final respJson = jsonDecode(respBody) as Map<String, dynamic>;

      if (kDebugMode) {
        print('Upload successful: ${respJson['id']}');
      }

      // **new: fetch & log the current contents of appDataFolder**
      // TODO: remove this after testing.
      try {
        final allFiles = await listDriveAppDataFiles(accessToken);
        if (kDebugMode) {
          print('Current appDataFolder files after upload:');
          for (var f in allFiles) {
            print(' - ${f['name']} (${f['id']}) ${f['modifiedTime']}');
          }
        }
      } catch (e) {
        if (kDebugMode) {
          print('Failed to list appData files after upload: $e');
        }
      }

      return {'id': respJson['id'], 'modifiedTime': respJson['modifiedTime']};
    } else if (putResp.statusCode == 308) {
      // * Resume incomplete: partial upload
      // ? In a real implementation, you'd parse "Range" header and resume from next byte.
      final range = putResp.headers.value('range');
      if (kDebugMode) {
        print(
          'Upload incomplete, server returned 308 Resume Incomplete. Range: $range',
        );
      }
      Analytics.logError(
        errorMessage:
            'Upload incomplete, server returned 308 Resume Incomplete. Range: $range',
      );
      throw Exception('Upload incomplete, range: $range');
    } else {
      if (kDebugMode) {
        print(
          'Upload failed with status: ${putResp.statusCode}\n Response body: ${await putResp.transform(utf8.decoder).join()}',
        );
      }
      throw Exception('Upload failed: ${putResp.statusCode}');
    }
  } catch (e) {
    if (kDebugMode) {
      print('Error in uploadOrUpdateResumable: $e');
    }
    Analytics.logError(errorMessage: 'Error in uploadOrUpdateResumable: $e');
    // rethrow;
    return null;
  }
}

Future<void> deleteGDriveAppDataFile({
  required String accessToken,
  required String fileId,
}) async {
  final client = HttpClient();

  final request = await client.deleteUrl(
    Uri.parse('https://www.googleapis.com/drive/v3/files/$fileId'),
  );

  request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $accessToken');

  final response = await request.close();
  final body = await response.transform(utf8.decoder).join();

  if (response.statusCode != 204) {
    if (kDebugMode) {
      print('Delete failed: ${response.statusCode}, Body: $body');
      Analytics.logError(
        errorMessage:
            'Failed to delete file $fileId from appDataFolder: ${response.statusCode}, Body: $body',
      );
    }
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

  try {
    // TODO: Pause UI interactions during restore, as it can cause issues if user tries to edit entries while we're restoring and saving entries in the background. Maybe a simple "Restoring, please wait..." dialog that blocks interaction until restore is done.
    // DialogHelper.showLoading(
    //   'Restoring entries, please wait...',
    // );
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => DialogHelper.successSnackBar(body: "Restore started."),
    );
    final httpClient = HttpClient();
    // final restoredMediaPaths = <String>[];

    // * List every file in appDataFolder (paginated).
    final List<Map<String, dynamic>> files =
        await listDriveAppDataFiles(accessToken);

    // * Restore the journal JSON last, after its media is on disk.
    files.sort((a, b) {
      final aJson = (a['name'] as String).endsWith('.json') ? 1 : 0;
      final bJson = (b['name'] as String).endsWith('.json') ? 1 : 0;
      return aJson - bJson;
    });

    // * Loop through each file
    for (final file in files) {
      final fileId = file['id'];
      final fileName = file['name'];
      final mimeType = file['mimeType'];

      if (kDebugMode) {
        print('Restoring file: $fileName (mime: $mimeType)');
      }

      // * Download each file into memory
      final downloadUrl = Uri.parse(
        'https://www.googleapis.com/drive/v3/files/$fileId?alt=media',
      );

      final downloadReq = await httpClient.getUrl(downloadUrl);
      downloadReq.headers.set(
        HttpHeaders.authorizationHeader,
        'Bearer $accessToken',
      );

      final downloadResp = await downloadReq.close();

      if (downloadResp.statusCode != 200) {
        if (kDebugMode) {
          print("Failed to download file $fileName");
        }
        continue;
      }

      // * Stream straight to a temp file; buffering a video in memory can
      // * exhaust the heap.
      final tempDir = await getTemporaryDirectory();
      final tempFile = File('${tempDir.path}/${fileName.split('/').last}');
      await downloadResp.pipe(tempFile.openWrite());

      // * Handle JSON file separately
      if (fileName.endsWith('.json')) {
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
          DialogHelper.successSnackBar(body: 'Entries imported successfully');
        } else {
          DialogHelper.errorSnackBar(
            body: 'No valid entries found in the file.',
          );
        }
        continue;
      }

      // * Determine media type
      final type = AppFunctions().determineFileType(fileName, mimeType);

      if (kDebugMode) {
        print('Determined file type for $fileName: $type');
      }

      // * Restore media using your existing saveFile()
      final savedPath = await AppFunctions().saveFile(
        isOnline: false,
        file: tempFile,
        name: fileName,
        type: type,
      );

      if (savedPath == null) {
        if (kDebugMode) {
          print("Failed to save restored media file $fileName");
        }
        continue;
      }
    }
  } catch (e) {
    DialogHelper.hideLoading();
    if (kDebugMode) {
      print('Error during restoreAllBackups: $e');
    }
    Analytics.logError(errorMessage: 'Error during restoreAllBackups: $e');
    DialogHelper.errorSnackBar(body: "Restore failed: $e");
    initialData.performingRestore = false;
    AppDataController().updateData(initialData);
    return false;
  }

  DialogHelper.hideLoading();
  DialogHelper.successSnackBar(body: "Restore completed successfully.");
  initialData.performingRestore = false;
  AppDataController().updateData(initialData);
  return true;
}
