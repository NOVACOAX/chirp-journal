import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:chirp_journal/services/drive_client.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late Directory tempDir;
  late List<Duration> sleeps;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('drive_client_test');
    sleeps = [];
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  DriveClient makeClient(
    MockClientHandler handler, {
    Future<String?> Function()? refresh,
  }) => DriveClient(
    client: MockClient(handler),
    accessToken: 'old',
    refreshToken: refresh ?? () async => 'new',
    random: Random(1),
    sleep: (d) async => sleeps.add(d),
  );

  final bytes = utf8.encode('hello drive');
  final file = DriveFile(
    id: 'f1',
    name: 'a.jpg',
    size: bytes.length,
    md5Checksum: md5.convert(bytes).toString(),
  );

  group('RetryPolicy', () {
    test('backs off 1, 2, 4, 8 seconds plus under 500 ms of jitter', () {
      const policy = RetryPolicy();
      final random = Random(1);
      for (var retry = 1; retry <= 4; retry++) {
        final delay = policy.delayBefore(retry, random);
        final base = Duration(seconds: 1 << (retry - 1));
        expect(delay >= base, isTrue);
        expect(delay < base + const Duration(milliseconds: 500), isTrue);
      }
    });

    test('retries 429 and 5xx only', () {
      expect(RetryPolicy.isRetryableStatus(429), isTrue);
      expect(RetryPolicy.isRetryableStatus(500), isTrue);
      expect(RetryPolicy.isRetryableStatus(503), isTrue);
      expect(RetryPolicy.isRetryableStatus(400), isFalse);
      expect(RetryPolicy.isRetryableStatus(403), isFalse);
      expect(RetryPolicy.isRetryableStatus(404), isFalse);
    });
  });

  group('downloadFile', () {
    test('retries 503 and socket errors, then succeeds', () async {
      var calls = 0;
      final drive = makeClient((request) async {
        calls++;
        if (calls == 1) return http.Response('busy', 503);
        if (calls == 2) throw const SocketException('reset');
        return http.Response.bytes(bytes, 200);
      });
      final target = File('${tempDir.path}/a.jpg');

      await drive.downloadFile(file, target);

      expect(calls, 3);
      expect(sleeps, hasLength(2));
      expect(await target.readAsBytes(), bytes);
      expect(File('${target.path}.partial').existsSync(), isFalse);
    });

    test('gives up after 5 attempts and leaves no file', () async {
      var calls = 0;
      final drive = makeClient((request) async {
        calls++;
        return http.Response('down', 500);
      });
      final target = File('${tempDir.path}/a.jpg');

      await expectLater(
        drive.downloadFile(file, target),
        throwsA(isA<DriveHttpException>()),
      );
      expect(calls, 5);
      expect(target.existsSync(), isFalse);
      expect(File('${target.path}.partial').existsSync(), isFalse);
    });

    test('does not retry 403', () async {
      var calls = 0;
      final drive = makeClient((request) async {
        calls++;
        return http.Response('no', 403);
      });
      await expectLater(
        drive.downloadFile(file, File('${tempDir.path}/a.jpg')),
        throwsA(isA<DriveHttpException>()),
      );
      expect(calls, 1);
    });

    test('refreshes the token once on 401', () async {
      final tokens = <String?>[];
      var refreshes = 0;
      final drive = makeClient(
        (request) async {
          tokens.add(request.headers['authorization']);
          return request.headers['authorization'] == 'Bearer new'
              ? http.Response.bytes(bytes, 200)
              : http.Response('expired', 401);
        },
        refresh: () async {
          refreshes++;
          return 'new';
        },
      );

      await drive.downloadFile(file, File('${tempDir.path}/a.jpg'));

      expect(refreshes, 1);
      expect(tokens, ['Bearer old', 'Bearer new']);
      expect(sleeps, isEmpty);
    });

    test('a second 401 after refreshing fails', () async {
      var refreshes = 0;
      final drive = makeClient(
        (request) async => http.Response('expired', 401),
        refresh: () async {
          refreshes++;
          return 'new';
        },
      );
      await expectLater(
        drive.downloadFile(file, File('${tempDir.path}/a.jpg')),
        throwsA(isA<DriveHttpException>()),
      );
      expect(refreshes, 1);
    });

    test('rejects a short download and retries it', () async {
      var calls = 0;
      final drive = makeClient((request) async {
        calls++;
        return calls == 1
            ? http.Response.bytes(bytes.sublist(0, 3), 200)
            : http.Response.bytes(bytes, 200);
      });
      final target = File('${tempDir.path}/a.jpg');

      await drive.downloadFile(file, target);

      expect(calls, 2);
      expect(await target.readAsBytes(), bytes);
    });

    test('rejects a checksum mismatch', () async {
      final drive = makeClient(
        (request) async => http.Response.bytes(utf8.encode('hello DRIVE'), 200),
      );
      final target = File('${tempDir.path}/a.jpg');

      await expectLater(
        drive.downloadFile(file, target),
        throwsA(isA<DriveIntegrityException>()),
      );
      expect(target.existsSync(), isFalse);
    });

    test('a failed download keeps an existing file intact', () async {
      final target = File('${tempDir.path}/a.jpg')
        ..writeAsStringSync('original');
      final drive = makeClient(
        (request) async => http.Response.bytes(bytes.sublist(0, 2), 200),
      );

      await expectLater(
        drive.downloadFile(file, target),
        throwsA(isA<DriveIntegrityException>()),
      );
      expect(target.readAsStringSync(), 'original');
    });
  });

  test('listAppDataFiles follows nextPageToken', () async {
    final drive = makeClient((request) async {
      final page = request.url.queryParameters['pageToken'];
      return http.Response(
        jsonEncode(
          page == null
              ? {
                  'nextPageToken': 'p2',
                  'files': [
                    {'id': '1', 'name': 'a', 'size': '10'},
                  ],
                }
              : {
                  'files': [
                    {'id': '2', 'name': 'b', 'md5Checksum': 'abc'},
                  ],
                },
        ),
        200,
      );
    });

    final files = await drive.listAppDataFiles();

    expect(files.map((f) => f.id), ['1', '2']);
    expect(files.first.size, 10);
    expect(files.last.md5Checksum, 'abc');
  });

  group('uploadFile', () {
    late File source;

    setUp(() {
      source = File('${tempDir.path}/upload.bin')..writeAsBytesSync(bytes);
    });

    test('creates a new file through a resumable session', () async {
      final methods = <String>[];
      final drive = makeClient((request) async {
        methods.add('${request.method} ${request.url.path}');
        if (request.url.path == '/drive/v3/files') {
          return http.Response(jsonEncode({'files': []}), 200);
        }
        if (request.url.path == '/upload/drive/v3/files') {
          expect(jsonDecode(request.body)['parents'], ['appDataFolder']);
          return http.Response(
            '',
            200,
            headers: {'location': 'https://upload.example/session'},
          );
        }
        expect(request.bodyBytes, bytes);
        return http.Response(jsonEncode({'id': 'new-id'}), 200);
      });

      final id = await drive.uploadFile(
        file: source,
        name: 'upload.bin',
        mimeType: 'application/octet-stream',
      );

      expect(id, 'new-id');
      expect(methods, [
        'GET /drive/v3/files',
        'POST /upload/drive/v3/files',
        'PUT /session',
      ]);
    });

    test('resumes from the offset Drive reports after a 503', () async {
      var puts = 0;
      String? resumedRange;
      List<int>? resumedBody;
      final drive = makeClient((request) async {
        if (request.url.path == '/drive/v3/files') {
          return http.Response(
            jsonEncode({
              'files': [
                {'id': 'existing'},
              ],
            }),
            200,
          );
        }
        if (request.url.path.startsWith('/upload/')) {
          expect(request.method, 'PATCH');
          return http.Response(
            '',
            200,
            headers: {'location': 'https://upload.example/session'},
          );
        }
        puts++;
        if (puts == 1) return http.Response('busy', 503);
        if (request.headers['content-range'] == 'bytes */${bytes.length}') {
          return http.Response('', 308, headers: {'range': 'bytes=0-4'});
        }
        resumedRange = request.headers['content-range'];
        resumedBody = request.bodyBytes;
        return http.Response(jsonEncode({'id': 'existing'}), 200);
      });

      final id = await drive.uploadFile(
        file: source,
        name: 'upload.bin',
        mimeType: 'application/octet-stream',
      );

      expect(id, 'existing');
      expect(resumedRange, 'bytes 5-${bytes.length - 1}/${bytes.length}');
      expect(resumedBody, bytes.sublist(5));
      expect(sleeps, hasLength(1));
    });

    test('does not retry a 400', () async {
      var puts = 0;
      final drive = makeClient((request) async {
        if (request.url.path == '/drive/v3/files') {
          return http.Response(jsonEncode({'files': []}), 200);
        }
        if (request.url.path.startsWith('/upload/')) {
          return http.Response(
            '',
            200,
            headers: {'location': 'https://upload.example/session'},
          );
        }
        puts++;
        return http.Response('bad', 400);
      });

      await expectLater(
        drive.uploadFile(
          file: source,
          name: 'upload.bin',
          mimeType: 'application/octet-stream',
        ),
        throwsA(isA<DriveHttpException>()),
      );
      expect(puts, 1);
    });
  });

  test('deleteFile treats 404 as already deleted', () async {
    final drive = makeClient((request) async => http.Response('', 404));
    await drive.deleteFile('gone');
  });
}
