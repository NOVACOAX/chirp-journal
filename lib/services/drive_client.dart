import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// When and how long to wait before retrying a Drive request.
class RetryPolicy {
  const RetryPolicy({
    this.maxAttempts = 5,
    this.baseDelay = const Duration(seconds: 1),
    this.maxJitter = const Duration(milliseconds: 500),
    this.requestTimeout = const Duration(seconds: 60),
    this.idleTimeout = const Duration(seconds: 60),
  });

  /// Total tries, the first one included.
  final int maxAttempts;

  /// Wait before the first retry. Doubles each time: 1 s, 2 s, 4 s, 8 s.
  final Duration baseDelay;

  /// Random extra wait added to each delay, so many failed requests don't
  /// all retry at the same moment.
  final Duration maxJitter;

  /// How long to wait for response headers.
  final Duration requestTimeout;

  /// How long a download may go without receiving any bytes.
  final Duration idleTimeout;

  /// Delay before retry number [retry] (1 for the first retry).
  Duration delayBefore(int retry, Random random) {
    final backoff = baseDelay * pow(2, retry - 1).toInt();
    final jitterMs = maxJitter.inMilliseconds;
    return backoff +
        Duration(milliseconds: jitterMs == 0 ? 0 : random.nextInt(jitterMs));
  }

  /// 429 and 5xx are worth retrying. Other 4xx are not, except 401,
  /// which is handled separately by refreshing the token once.
  static bool isRetryableStatus(int status) => status == 429 || status >= 500;

  /// Network failures that a retry may fix.
  static bool isRetryableError(Object error) =>
      error is SocketException ||
      error is TimeoutException ||
      error is HttpException ||
      error is HandshakeException ||
      error is http.ClientException ||
      error is DriveIntegrityException;
}

/// Drive answered with a status the caller didn't expect.
class DriveHttpException implements Exception {
  DriveHttpException(this.statusCode, [this.body = '']);

  final int statusCode;
  final String body;

  @override
  String toString() => 'Drive returned HTTP $statusCode';
}

/// A download finished but its size or checksum doesn't match Drive's.
class DriveIntegrityException implements Exception {
  DriveIntegrityException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Metadata for one file in the app's Drive `appDataFolder`.
class DriveFile {
  DriveFile({
    required this.id,
    required this.name,
    this.mimeType,
    this.modifiedTime,
    this.size,
    this.md5Checksum,
    this.createdTime,
  });

  factory DriveFile.fromJson(Map<String, dynamic> json) => DriveFile(
    id: json['id'] as String,
    name: json['name'] as String? ?? '',
    mimeType: json['mimeType'] as String?,
    modifiedTime: json['modifiedTime'] as String?,
    // * Drive sends sizes as strings (they can exceed 2^53).
    size: int.tryParse('${json['size']}'),
    md5Checksum: json['md5Checksum'] as String?,
    createdTime: DateTime.tryParse('${json['createdTime'] ?? ''}'),
  );

  final String id;
  final String name;
  final String? mimeType;
  final String? modifiedTime;
  final int? size;
  final String? md5Checksum;
  final DateTime? createdTime;
}

/// The file fields every listing asks Drive for.
const _fileFields =
    'id,name,mimeType,modifiedTime,size,md5Checksum,createdTime';

/// One entry in Drive's change feed for `appDataFolder`.
class DriveChange {
  DriveChange({required this.fileId, required this.removed, this.file});

  final String fileId;

  /// The file was deleted or is no longer visible to the app.
  final bool removed;
  final DriveFile? file;
}

/// One file that failed to back up or restore, and why.
class DriveFailure {
  DriveFailure(this.name, this.reason);

  final String name;
  final String reason;
}

/// A short reason to show the user for [error].
String describeDriveError(Object error) {
  if (error is DriveHttpException) {
    return switch (error.statusCode) {
      401 => 'Google sign-in expired. Sign in again.',
      403 => 'Drive refused access (HTTP 403).',
      404 => 'Not found on Drive.',
      429 => 'Drive is rate limiting. Try again later.',
      >= 500 => 'Drive is having problems (HTTP ${error.statusCode}).',
      _ => 'Drive returned HTTP ${error.statusCode}.',
    };
  }
  if (error is DriveIntegrityException) {
    return 'The download was incomplete or corrupted.';
  }
  if (error is SocketException ||
      error is HandshakeException ||
      error is http.ClientException) {
    return 'No connection to Drive.';
  }
  if (error is TimeoutException) return 'Drive took too long to respond.';
  if (error is FileSystemException) return 'Could not write the file.';
  return error.toString();
}

/// Drive v3 calls for the app's `appDataFolder`, with retries, one token
/// refresh on 401, verified downloads and resumable uploads that pick up
/// where they stopped.
class DriveClient {
  DriveClient({
    required http.Client client,
    required String accessToken,
    required Future<String?> Function() refreshToken,
    this.policy = const RetryPolicy(),
    Random? random,
    Future<void> Function(Duration)? sleep,
  }) : _client = client,
       _token = accessToken,
       _refreshToken = refreshToken,
       _random = random ?? Random(),
       _sleep = sleep ?? Future<void>.delayed;

  static const _host = 'www.googleapis.com';

  final http.Client _client;
  final Future<String?> Function() _refreshToken;
  final Random _random;
  final Future<void> Function(Duration) _sleep;
  final RetryPolicy policy;
  String _token;

  /// The current access token, which may have been refreshed.
  String get accessToken => _token;

  void close() => _client.close();

  /// Runs [run] until it succeeds, retrying network errors, 429 and 5xx with
  /// backoff, and refreshing the token once if Drive answers 401.
  Future<T> _retry<T>(Future<T> Function(String token) run) async {
    var refreshed = false;
    for (var attempt = 1; ; attempt++) {
      try {
        return await run(_token);
      } on DriveHttpException catch (e) {
        if (e.statusCode == 401 && !refreshed) {
          refreshed = true;
          await _refresh();
          attempt--; // * The refresh doesn't use up an attempt.
          continue;
        }
        if (!RetryPolicy.isRetryableStatus(e.statusCode) ||
            attempt >= policy.maxAttempts) {
          rethrow;
        }
      } catch (e) {
        if (!RetryPolicy.isRetryableError(e) || attempt >= policy.maxAttempts) {
          rethrow;
        }
      }
      await _sleep(policy.delayBefore(attempt, _random));
    }
  }

  Future<void> _refresh() async {
    final token = await _refreshToken();
    if (token == null) throw DriveHttpException(401, 'Token refresh failed');
    _token = token;
  }

  http.Request _request(String method, Uri uri, String token) =>
      http.Request(method, uri)
        ..headers[HttpHeaders.authorizationHeader] = 'Bearer $token';

  /// Sends [request] and throws [DriveHttpException] unless the status is in
  /// [ok].
  Future<http.StreamedResponse> _send(
    http.BaseRequest request, {
    Set<int> ok = const {200},
  }) async {
    final response = await _client.send(request).timeout(policy.requestTimeout);
    if (!ok.contains(response.statusCode)) {
      final body = await response.stream.bytesToString().timeout(
        policy.idleTimeout,
        onTimeout: () => '',
      );
      throw DriveHttpException(response.statusCode, body);
    }
    return response;
  }

  Future<Map<String, dynamic>> _getJson(Uri uri) => _retry((token) async {
    final response = await _send(_request('GET', uri, token));
    final body = await response.stream.bytesToString();
    return jsonDecode(body) as Map<String, dynamic>;
  });

  /// Every file in `appDataFolder`, following pagination to the end.
  Future<List<DriveFile>> listAppDataFiles() async {
    final files = <DriveFile>[];
    String? pageToken;
    do {
      final json = await _getJson(
        Uri.https(_host, '/drive/v3/files', {
          'spaces': 'appDataFolder',
          'fields': 'nextPageToken,files($_fileFields)',
          'pageSize': '1000',
          if (pageToken != null) 'pageToken': pageToken,
        }),
      );
      files.addAll(
        (json['files'] as List? ?? const []).cast<Map<String, dynamic>>().map(
          DriveFile.fromJson,
        ),
      );
      pageToken = json['nextPageToken'] as String?;
    } while (pageToken != null);
    return files;
  }

  /// The token that marks "now" in the change feed. Changes made after this
  /// call are returned by [listChanges] with this token.
  Future<String> startPageToken() async {
    final json = await _getJson(
      Uri.https(_host, '/drive/v3/changes/startPageToken'),
    );
    return json['startPageToken'] as String;
  }

  /// Every `appDataFolder` change since [pageToken], following pagination to
  /// the end. Returns the token to pass next time. Throws
  /// [DriveHttpException] with 404 or 410 when the token is no longer valid.
  Future<({List<DriveChange> changes, String nextToken})> listChanges(
    String pageToken,
  ) async {
    final changes = <DriveChange>[];
    String? token = pageToken;
    while (true) {
      final json = await _getJson(
        Uri.https(_host, '/drive/v3/changes', {
          'pageToken': token!,
          'spaces': 'appDataFolder',
          'pageSize': '1000',
          'fields':
              'nextPageToken,newStartPageToken,'
              'changes(fileId,removed,file($_fileFields,trashed))',
        }),
      );
      for (final raw
          in (json['changes'] as List? ?? const [])
              .cast<Map<String, dynamic>>()) {
        final file = raw['file'] as Map<String, dynamic>?;
        changes.add(
          DriveChange(
            fileId: raw['fileId'] as String,
            removed: raw['removed'] == true || file?['trashed'] == true,
            file: file == null ? null : DriveFile.fromJson(file),
          ),
        );
      }
      final next = json['newStartPageToken'] as String?;
      if (next != null) return (changes: changes, nextToken: next);
      token = json['nextPageToken'] as String?;
      if (token == null) {
        throw DriveHttpException(500, 'Change feed ended without a token');
      }
    }
  }

  /// The whole content of a small file, such as one entry's JSON.
  Future<List<int>> readBytes(String fileId) => _retry((token) async {
    final response = await _send(
      _request(
        'GET',
        Uri.https(_host, '/drive/v3/files/$fileId', {'alt': 'media'}),
        token,
      ),
    );
    return response.stream.toBytes().timeout(policy.idleTimeout);
  });

  /// Writes a small file in one request: replaces [existingId] when given,
  /// otherwise creates a new file called [name]. Returns the file id.
  Future<String> writeBytes({
    required String name,
    required List<int> bytes,
    required String mimeType,
    String? existingId,
  }) => _retry((token) async {
    const boundary = 'chirp-journal-boundary';
    final metadata = jsonEncode({
      'name': name,
      if (existingId == null) 'parents': ['appDataFolder'],
    });
    final body = <int>[
      ...utf8.encode(
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$metadata\r\n'
        '--$boundary\r\n'
        'Content-Type: $mimeType\r\n\r\n',
      ),
      ...bytes,
      ...utf8.encode('\r\n--$boundary--'),
    ];
    final uri = existingId == null
        ? Uri.https(_host, '/upload/drive/v3/files', {
            'uploadType': 'multipart',
            'fields': 'id',
          })
        : Uri.https(_host, '/upload/drive/v3/files/$existingId', {
            'uploadType': 'multipart',
            'fields': 'id',
          });
    final request = _request(existingId == null ? 'POST' : 'PATCH', uri, token)
      ..headers[HttpHeaders.contentTypeHeader] =
          'multipart/related; boundary=$boundary'
      ..bodyBytes = body;
    final response = await _send(request);
    final json =
        jsonDecode(await response.stream.bytesToString())
            as Map<String, dynamic>;
    return json['id'] as String;
  });

  /// Renames [fileId] without touching its content.
  Future<void> renameFile(String fileId, String name) => _retry((token) async {
    final request =
        _request('PATCH', Uri.https(_host, '/drive/v3/files/$fileId'), token)
          ..headers[HttpHeaders.contentTypeHeader] =
              'application/json; charset=UTF-8'
          ..body = jsonEncode({'name': name});
    final response = await _send(request);
    await response.stream.drain<void>();
  });

  /// Copies [fileId] inside Drive (no download or upload) to a new
  /// `appDataFolder` file called [name]. Returns the new file id.
  Future<String> copyFile(String fileId, String name) => _retry((token) async {
    final request =
        _request(
            'POST',
            Uri.https(_host, '/drive/v3/files/$fileId/copy', {'fields': 'id'}),
            token,
          )
          ..headers[HttpHeaders.contentTypeHeader] =
              'application/json; charset=UTF-8'
          ..body = jsonEncode({
            'name': name,
            'parents': ['appDataFolder'],
          });
    final response = await _send(request);
    final json =
        jsonDecode(await response.stream.bytesToString())
            as Map<String, dynamic>;
    return json['id'] as String;
  });

  /// The `appDataFolder` files called [name]. There can be duplicates.
  Future<List<DriveFile>> findAppDataFiles(String name) async {
    final escaped = name.replaceAll(r'\', r'\\').replaceAll("'", r"\'");
    final json = await _getJson(
      Uri.https(_host, '/drive/v3/files', {
        'q':
            "name = '$escaped' and 'appDataFolder' in parents "
            'and trashed = false',
        'fields': 'files($_fileFields)',
        'spaces': 'appDataFolder',
      }),
    );
    return (json['files'] as List? ?? const [])
        .cast<Map<String, dynamic>>()
        .map(DriveFile.fromJson)
        .toList();
  }

  /// Ids of the `appDataFolder` files called [name]. There can be duplicates.
  Future<List<String>> findAppDataFileIds(String name) async => [
    for (final file in await findAppDataFiles(name)) file.id,
  ];

  /// Deletes a file. A file that is already gone counts as deleted.
  Future<void> deleteFile(String fileId) => _retry((token) async {
    final response = await _send(
      _request('DELETE', Uri.https(_host, '/drive/v3/files/$fileId'), token),
      ok: const {200, 204, 404},
    );
    await response.stream.drain<void>();
  });

  /// Downloads [file] to [target]. Writes to `<target>.partial` first and
  /// renames it only after the size and MD5 checksum (when Drive has one)
  /// match, so a failed download never leaves a half-written [target].
  Future<void> downloadFile(DriveFile file, File target) => _retry((
    token,
  ) async {
    final partial = File('${target.path}.partial');
    try {
      final response = await _send(
        _request(
          'GET',
          Uri.https(_host, '/drive/v3/files/${file.id}', {'alt': 'media'}),
          token,
        ),
      );

      await partial.parent.create(recursive: true);
      final digest = _DigestSink();
      final hash = md5.startChunkedConversion(digest);
      final out = partial.openWrite();
      var received = 0;
      try {
        await for (final chunk in response.stream.timeout(policy.idleTimeout)) {
          out.add(chunk);
          hash.add(chunk);
          received += chunk.length;
        }
      } finally {
        await out.close();
      }
      hash.close();

      if (file.size != null && received != file.size) {
        throw DriveIntegrityException(
          '${file.name}: got $received of ${file.size} bytes',
        );
      }
      final checksum = file.md5Checksum;
      if (checksum != null && digest.value.toString() != checksum) {
        throw DriveIntegrityException('${file.name}: checksum mismatch');
      }
      await partial.rename(target.path);
    } catch (_) {
      if (await partial.exists()) await partial.delete();
      rethrow;
    }
  });

  /// Uploads [file] to `appDataFolder` as [name], replacing the existing
  /// file of that name if there is one. Uses a resumable session: after a
  /// failure it asks Drive how much arrived and sends only the rest. With
  /// [replaceExisting] false it always creates a new file, which saves a
  /// lookup when the caller knows there is none. Returns the Drive file id.
  Future<String> uploadFile({
    required File file,
    required String name,
    required String mimeType,
    bool replaceExisting = true,
  }) async {
    final total = await file.length();
    final existingIds = replaceExisting
        ? await findAppDataFileIds(name)
        : const <String>[];
    final existingId = existingIds.isEmpty ? null : existingIds.first;

    Uri? session;
    var offset = 0;
    var checkStatus = false;
    var refreshed = false;

    for (var attempt = 1; ; attempt++) {
      try {
        session ??= await _startUpload(
          existingId: existingId,
          name: name,
          mimeType: mimeType,
          total: total,
        );
        if (checkStatus) {
          checkStatus = false;
          final status = await _uploadStatus(session, total);
          if (status.fileId != null) return status.fileId!;
          offset = status.nextOffset;
        }
        return await _uploadFrom(session, file, offset, total, mimeType);
      } on _UploadIncomplete catch (e) {
        // * Drive kept part of the body. Send the rest straight away.
        offset = e.nextOffset;
        if (attempt >= policy.maxAttempts) {
          throw DriveHttpException(308, 'Upload of $name did not complete');
        }
        continue;
      } on DriveHttpException catch (e) {
        if (e.statusCode == 401 && !refreshed) {
          refreshed = true;
          await _refresh();
          checkStatus = session != null;
          attempt--;
          continue;
        }
        if (e.statusCode == 404 || e.statusCode == 410) {
          // * The upload session expired. Start a new one from byte 0.
          session = null;
          offset = 0;
        } else if (!RetryPolicy.isRetryableStatus(e.statusCode)) {
          rethrow;
        } else {
          checkStatus = session != null;
        }
        if (attempt >= policy.maxAttempts) rethrow;
      } catch (e) {
        if (!RetryPolicy.isRetryableError(e) || attempt >= policy.maxAttempts) {
          rethrow;
        }
        checkStatus = session != null;
      }
      await _sleep(policy.delayBefore(attempt, _random));
    }
  }

  Future<Uri> _startUpload({
    required String? existingId,
    required String name,
    required String mimeType,
    required int total,
  }) async {
    final uri = existingId != null
        ? Uri.https(_host, '/upload/drive/v3/files/$existingId', {
            'uploadType': 'resumable',
          })
        : Uri.https(_host, '/upload/drive/v3/files', {
            'uploadType': 'resumable',
          });
    final request = _request(existingId != null ? 'PATCH' : 'POST', uri, _token)
      ..headers[HttpHeaders.contentTypeHeader] =
          'application/json; charset=UTF-8'
      ..headers['X-Upload-Content-Type'] = mimeType
      ..headers['X-Upload-Content-Length'] = '$total'
      ..body = jsonEncode({
        'name': name,
        // * Only set the parent when creating a file.
        if (existingId == null) 'parents': ['appDataFolder'],
      });
    final response = await _send(request, ok: const {200, 201});
    await response.stream.drain<void>();
    final location = response.headers['location'];
    if (location == null) {
      throw DriveHttpException(500, 'No upload session URI returned');
    }
    return Uri.parse(location);
  }

  Future<String> _uploadFrom(
    Uri session,
    File file,
    int offset,
    int total,
    String mimeType,
  ) async {
    final request = _FileRequest('PUT', session, file, offset)
      ..headers[HttpHeaders.authorizationHeader] = 'Bearer $_token'
      ..headers[HttpHeaders.contentTypeHeader] = mimeType
      ..contentLength = total - offset;
    if (offset > 0) {
      request.headers['Content-Range'] = 'bytes $offset-${total - 1}/$total';
    }

    final sending = _send(request, ok: const {200, 201, 308});
    final response = await sending;
    final body = await response.stream.bytesToString();
    if (response.statusCode == 308) {
      throw _UploadIncomplete(_nextOffset(response.headers['range']));
    }
    return (jsonDecode(body) as Map<String, dynamic>)['id'] as String;
  }

  /// Asks Drive how much of an interrupted upload it has.
  Future<({String? fileId, int nextOffset})> _uploadStatus(
    Uri session,
    int total,
  ) async {
    final request = _request('PUT', session, _token)
      ..headers['Content-Range'] = 'bytes */$total';
    final response = await _send(request, ok: const {200, 201, 308});
    final body = await response.stream.bytesToString();
    if (response.statusCode == 308) {
      return (fileId: null, nextOffset: _nextOffset(response.headers['range']));
    }
    final id = (jsonDecode(body) as Map<String, dynamic>)['id'] as String;
    return (fileId: id, nextOffset: total);
  }

  /// Parses a resumable upload `Range: bytes=0-N` header. No header means
  /// Drive has nothing yet.
  static int _nextOffset(String? range) {
    final match = RegExp(r'bytes=\d+-(\d+)').firstMatch(range ?? '');
    return match == null ? 0 : int.parse(match.group(1)!) + 1;
  }
}

/// A request whose body is read from [file] starting at [offset], only as
/// fast as the connection takes it, so large videos never sit in memory.
class _FileRequest extends http.BaseRequest {
  _FileRequest(super.method, super.url, this.file, this.offset);

  final File file;
  final int offset;

  @override
  http.ByteStream finalize() {
    super.finalize();
    return http.ByteStream(file.openRead(offset));
  }
}

class _UploadIncomplete implements Exception {
  _UploadIncomplete(this.nextOffset);

  final int nextOffset;
}

class _DigestSink implements Sink<Digest> {
  late Digest value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}
