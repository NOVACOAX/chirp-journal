import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/drive_client.dart';
import 'package:chirp_journal/services/sync/drive_sync_backend.dart';
import 'package:chirp_journal/services/sync/sync_backend.dart';
import 'package:chirp_journal/services/vault/vault_key_record.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Enough of Drive v3's `appDataFolder` API for [DriveSyncBackend].
class FakeDrive {
  final files = <String, ({String name, List<int> bytes, DateTime created})>{};
  final changes = <String>[]; // * File ids, in change order.
  int _next = 0;
  final requests = <String>[];
  String? pendingUploadName;

  String add(String name, List<int> bytes) {
    final id = 'id${_next++}';
    files[id] = (name: name, bytes: bytes, created: DateTime.utc(2026, 1, 1));
    changes.add(id);
    return id;
  }

  Map<String, dynamic> meta(String id) {
    final f = files[id]!;
    return {
      'id': id,
      'name': f.name,
      'size': '${f.bytes.length}',
      'md5Checksum': md5.convert(f.bytes).toString(),
      'createdTime': f.created.toIso8601String(),
    };
  }

  /// Splits a `multipart/related` body into its metadata and content.
  (Map<String, dynamic>, List<int>) _multipart(http.Request request) {
    final body = request.bodyBytes;
    final text = latin1.decode(body);
    final metaStart = text.indexOf('\r\n\r\n') + 4;
    final metaEnd = text.indexOf('\r\n--', metaStart);
    final meta = jsonDecode(text.substring(metaStart, metaEnd));
    final dataStart = text.indexOf('\r\n\r\n', metaEnd) + 4;
    final dataEnd = text.lastIndexOf('\r\n--');
    return (meta as Map<String, dynamic>, body.sublist(dataStart, dataEnd));
  }

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    final q = request.url.queryParameters;
    requests.add('${request.method} $path');
    http.Response json(Object body) => http.Response(jsonEncode(body), 200);

    if (path == '/drive/v3/changes/startPageToken') {
      return json({'startPageToken': '${changes.length}'});
    }
    if (path == '/drive/v3/changes') {
      final from = int.parse(q['pageToken']!);
      return json({
        'newStartPageToken': '${changes.length}',
        'changes': [
          for (final id in changes.skip(from))
            files.containsKey(id)
                ? {'fileId': id, 'removed': false, 'file': meta(id)}
                : {'fileId': id, 'removed': true},
        ],
      });
    }
    if (path == '/drive/v3/files' && request.method == 'GET') {
      final match = RegExp(r"name = '([^']*)'").firstMatch(q['q'] ?? '');
      return json({
        'files': [
          for (final id in files.keys)
            if (match == null || files[id]!.name == match.group(1)) meta(id),
        ],
      });
    }
    final fileMatch = RegExp(r'^/drive/v3/files/([^/]+)$').firstMatch(path);
    if (fileMatch != null) {
      final id = fileMatch.group(1)!;
      if (!files.containsKey(id)) return http.Response('', 404);
      switch (request.method) {
        case 'GET':
          return http.Response.bytes(files[id]!.bytes, 200);
        case 'DELETE':
          files.remove(id);
          changes.add(id);
          return http.Response('', 204);
        case 'PATCH':
          final f = files[id]!;
          final name = (jsonDecode(request.body) as Map)['name'] as String;
          files[id] = (name: name, bytes: f.bytes, created: f.created);
          changes.add(id);
          return json({'id': id});
      }
    }
    if (path.startsWith('/upload/drive/v3/files')) {
      if (q['uploadType'] == 'resumable') {
        pendingUploadName = (jsonDecode(request.body) as Map)['name'];
        return http.Response(
          '',
          200,
          headers: {'location': 'https://upload.example/session'},
        );
      }
      final (meta, data) = _multipart(request);
      final existing = path.split('/').length > 5 ? path.split('/').last : null;
      if (existing != null) {
        if (!files.containsKey(existing)) return http.Response('', 404);
        final f = files[existing]!;
        files[existing] = (name: f.name, bytes: data, created: f.created);
        changes.add(existing);
        return json({'id': existing});
      }
      return json({'id': add(meta['name'] as String, data)});
    }
    if (path == '/session') {
      return json({'id': add(pendingUploadName!, request.bodyBytes)});
    }
    return http.Response('unexpected $path', 500);
  }

  DriveSyncBackend backend() => DriveSyncBackend(
    DriveClient(
      client: MockClient(handle),
      accessToken: 't',
      refreshToken: () async => 't',
      random: Random(1),
      sleep: (_) async {},
    ),
  );

  List<String> get names => [for (final f in files.values) f.name]..sort();
}

String md5Of(String s) => md5.convert(utf8.encode(s)).toString();

JournalModel entry(String id, {String text = 'hi', List<String>? images}) =>
    JournalModel(
      id: id,
      json: text,
      images: images ?? [],
      timestamp: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 5, 1),
    );

void main() {
  late FakeDrive fake;
  late DriveSyncBackend backend;
  late Directory temp;

  setUp(() async {
    fake = FakeDrive();
    backend = fake.backend();
    temp = await Directory.systemTemp.createTemp('drive_sync_backend');
  });

  tearDown(() => temp.deleteSync(recursive: true));

  test('push then full pull round-trips a record', () async {
    await backend.push(SyncRecord(entry('e1', text: 'beach'), {'a.jpg': 'h'}));

    final pull = await fake.backend().pull(null);

    expect(fake.names, ['entry-e1.json']);
    expect(pull.fullScan, isTrue);
    expect(pull.records.single.entry.json, 'beach');
    expect(pull.records.single.media, {'a.jpg': 'h'});
  });

  test('a second push updates the same file', () async {
    await backend.push(SyncRecord(entry('e1', text: 'one')));
    await fake.backend().push(SyncRecord(entry('e1', text: 'two')));

    expect(fake.names, ['entry-e1.json']);
    final pull = await backend.pull(null);
    expect(pull.records.single.entry.json, 'two');
  });

  test('pull with a cursor returns only later changes', () async {
    await backend.push(SyncRecord(entry('e1')));
    final first = await backend.pull(null);

    await fake.backend().push(SyncRecord(entry('e2')));
    final second = await backend.pull(first.cursor);

    expect(second.fullScan, isFalse);
    expect([for (final r in second.records) r.entry.id], ['e2']);
  });

  test('an expired cursor falls back to a full scan', () async {
    await backend.push(SyncRecord(entry('e1')));
    final drive = DriveSyncBackend(
      DriveClient(
        client: MockClient((request) async {
          if (request.url.path == '/drive/v3/changes') {
            return http.Response('', 410);
          }
          return fake.handle(request);
        }),
        accessToken: 't',
        refreshToken: () async => 't',
        sleep: (_) async {},
      ),
    );

    final pull = await drive.pull('99');

    expect(pull.fullScan, isTrue);
    expect(pull.records.single.entry.id, 'e1');
  });

  test('a full scan removes an older duplicate entry file', () async {
    final older = entry('e1', text: 'old')..updatedAt = DateTime(2026, 1, 1);
    fake.add(
      'entry-e1.json',
      utf8.encode(jsonEncode(SyncRecord(older).toJson())),
    );
    fake.add(
      'entry-e1.json',
      utf8.encode(jsonEncode(SyncRecord(entry('e1', text: 'new')).toJson())),
    );

    await backend.pull(null);

    expect(fake.names, ['entry-e1.json']);
    expect(fake.files.values.single.bytes, contains(utf8.encode('new').first));
  });

  group('let-go log', () {
    test('is its own file, pulled as letGo and never as a record', () async {
      await backend.push(SyncRecord(entry('e1')));
      await backend.pushLetGo([1, 2], DateTime.utc(2026, 5, 1));

      final pull = await fake.backend().pull(null);

      expect(fake.names, ['entry-e1.json', 'entry-stats-letgo.json']);
      expect([for (final r in pull.records) r.entry.id], ['e1']);
      expect(pull.letGo, [1, 2]);
      expect(pull.letGoUpdatedAt, DateTime.utc(2026, 5, 1));
    });

    test('a second push updates the same file', () async {
      await backend.pushLetGo([1], DateTime.utc(2026, 5, 1));
      await fake.backend().pushLetGo([1, 2], DateTime.utc(2026, 5, 2));

      expect(fake.names, ['entry-stats-letgo.json']);
      expect((await backend.pull(null)).letGo, [1, 2]);
    });

    test('a pull with a cursor has letGo only when it changed', () async {
      await backend.pushLetGo([1], DateTime.utc(2026, 5, 1));
      final first = await backend.pull(null);

      await fake.backend().push(SyncRecord(entry('e2')));
      final second = await backend.pull(first.cursor);
      expect(second.letGo, isNull);

      await fake.backend().pushLetGo([1, 2], DateTime.utc(2026, 5, 2));
      final third = await backend.pull(second.cursor);
      expect(third.letGo, [1, 2]);
      expect(third.records, isEmpty);
    });

    test('a pull with no let-go file has letGo null', () async {
      await backend.push(SyncRecord(entry('e1')));
      expect((await backend.pull(null)).letGo, isNull);
    });

    test('two copies of the file are merged, and both kept', () async {
      for (final times in [
        [1, 2],
        [2, 3],
      ]) {
        fake.add(
          'entry-stats-letgo.json',
          utf8.encode(
            jsonEncode(letGoPayload(times, DateTime.utc(2026, 5, times[0]))),
          ),
        );
      }

      final pull = await backend.pull(null);

      expect(pull.letGo!..sort(), [1, 2, 3]);
      expect(pull.letGoUpdatedAt, DateTime.utc(2026, 5, 2));
      expect(fake.names, hasLength(2));
    });
  });

  group('badges', () {
    test('is its own file, pulled as badges and never as a record', () async {
      await backend.push(SyncRecord(entry('e1')));
      await backend.pushLetGo([1], DateTime.utc(2026, 5, 1));
      await backend.pushBadges({'entries-1': 100}, DateTime.utc(2026, 5, 2));

      final pull = await fake.backend().pull(null);

      expect(fake.names, [
        'entry-e1.json',
        'entry-stats-badges.json',
        'entry-stats-letgo.json',
      ]);
      expect([for (final r in pull.records) r.entry.id], ['e1']);
      expect(pull.badges, {'entries-1': 100});
      expect(pull.badgesUpdatedAt, DateTime.utc(2026, 5, 2));
      expect(pull.letGo, [1]);
    });

    test('a second push updates the same file', () async {
      await backend.pushBadges({'entries-1': 100}, DateTime.utc(2026, 5, 1));
      await fake.backend().pushBadges({
        'entries-1': 100,
        'moods-1': 200,
      }, DateTime.utc(2026, 5, 2));

      expect(fake.names, ['entry-stats-badges.json']);
      expect((await backend.pull(null)).badges, {
        'entries-1': 100,
        'moods-1': 200,
      });
    });

    test('a pull with a cursor has badges only when they changed', () async {
      await backend.pushBadges({'entries-1': 100}, DateTime.utc(2026, 5, 1));
      final first = await backend.pull(null);

      await fake.backend().push(SyncRecord(entry('e2')));
      final second = await backend.pull(first.cursor);
      expect(second.badges, isNull);

      await fake.backend().pushBadges({
        'entries-1': 100,
        'moods-1': 200,
      }, DateTime.utc(2026, 5, 2));
      final third = await backend.pull(second.cursor);
      expect(third.badges, {'entries-1': 100, 'moods-1': 200});
      expect(third.records, isEmpty);
    });

    test('a pull with no badges file has badges null', () async {
      await backend.push(SyncRecord(entry('e1')));
      expect((await backend.pull(null)).badges, isNull);
    });

    test('two copies are merged with the earliest times, both kept', () async {
      fake.add(
        'entry-stats-badges.json',
        utf8.encode(
          jsonEncode(
            badgesPayload({
              'entries-1': 100,
              'moods-1': 300,
            }, DateTime.utc(2026, 5, 1)),
          ),
        ),
      );
      fake.add(
        'entry-stats-badges.json',
        utf8.encode(
          jsonEncode(
            badgesPayload({
              'moods-1': 200,
              'photos-1': 400,
            }, DateTime.utc(2026, 5, 2)),
          ),
        ),
      );

      final pull = await backend.pull(null);

      expect(pull.badges, {'entries-1': 100, 'moods-1': 200, 'photos-1': 400});
      expect(pull.badgesUpdatedAt, DateTime.utc(2026, 5, 2));
      expect(pull.records, isEmpty);
      expect(fake.names, hasLength(2));
    });
  });

  group('vault', () {
    VaultKeyRecord vaultRecord(String vaultId, DateTime createdAt) =>
        VaultKeyRecord(
          vaultId: vaultId,
          createdAt: createdAt,
          updatedAt: createdAt,
          pinSalt: List.filled(16, 1),
          pinIterations: 1000,
          pinWrapped: 'w',
          recoveryWrapped: 'r',
        );

    List<int> bytesOf(Map<String, dynamic> json) =>
        utf8.encode(jsonEncode(json));

    test('pushing a stub deletes the old file and creates a new one', () async {
      await backend.push(SyncRecord(entry('e1', text: 'plain words')));
      final plainId = fake.files.keys.single;

      final stub = JournalModel(
        id: 'e1',
        timestamp: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 5, 2),
        privacyLevel: 2,
        sealed: 'v1:abc',
      );
      await fake.backend().push(SyncRecord(stub));

      expect(fake.names, ['entry-e1.json']);
      expect(fake.files.containsKey(plainId), isFalse);
      expect(
        fake.requests,
        isNot(contains('POST /upload/drive/v3/files/$plainId')),
      );
      expect(
        fake.requests,
        isNot(contains('PATCH /upload/drive/v3/files/$plainId')),
      );
      final pull = await fake.backend().pull(null);
      expect(pull.records.single.entry.sealed, 'v1:abc');
      expect(
        utf8.decode(fake.files.values.single.bytes),
        isNot(contains('plain')),
      );

      // * Pushed again: still one file, replaced again.
      final stubId = fake.files.keys.single;
      await backend.push(SyncRecord(stub..updatedAt = DateTime(2026, 5, 3)));
      expect(fake.names, ['entry-e1.json']);
      expect(fake.files.containsKey(stubId), isFalse);
    });

    test(
      'vault-key file is read into SyncPull.vaultKey and not as a record',
      () async {
        await backend.push(SyncRecord(entry('e1')));
        final record = vaultRecord('v1', DateTime.utc(2026, 5, 1));
        await backend.pushVaultKey(
          vaultKeyPayload(record, DateTime.utc(2026, 5, 1, 9)),
          DateTime.utc(2026, 5, 1, 9),
        );

        final pull = await fake.backend().pull(null);

        expect(fake.names, ['entry-e1.json', 'entry-vault-key.json']);
        expect([for (final r in pull.records) r.entry.id], ['e1']);
        expect(pull.vaultKey!.vaultId, 'v1');
        expect(pull.vaultKeyUpdatedAt, DateTime.utc(2026, 5, 1, 9));

        // * A cursor pull has it only when it changed.
        await fake.backend().push(SyncRecord(entry('e2')));
        final later = await backend.pull(pull.cursor);
        expect(later.vaultKey, isNull);
      },
    );

    test('pushing the vault key replaces the file', () async {
      final record = vaultRecord('v1', DateTime.utc(2026, 5, 1));
      await backend.pushVaultKey(
        vaultKeyPayload(record, DateTime.utc(2026, 5, 1)),
        DateTime.utc(2026, 5, 1),
      );
      final first = fake.files.keys.single;
      record
        ..pinWrapped = 'new'
        ..updatedAt = DateTime.utc(2026, 5, 2);
      await fake.backend().pushVaultKey(
        vaultKeyPayload(record, DateTime.utc(2026, 5, 2)),
        DateTime.utc(2026, 5, 2),
      );

      expect(fake.names, ['entry-vault-key.json']);
      expect(fake.files.containsKey(first), isFalse);
      expect((await backend.pull(null)).vaultKey!.pinWrapped, 'new');
    });

    test('two vault-key files: the earlier vault wins', () async {
      final later = vaultRecord('v-later', DateTime.utc(2026, 5, 1));
      final earlier = vaultRecord('v-earlier', DateTime.utc(2026, 4, 1));
      fake.add(
        'entry-vault-key.json',
        bytesOf(vaultKeyPayload(later, DateTime.utc(2026, 5, 3))),
      );
      fake.add(
        'entry-vault-key.json',
        bytesOf(vaultKeyPayload(earlier, DateTime.utc(2026, 5, 2))),
      );

      final pull = await backend.pull(null);

      expect(pull.vaultKey!.vaultId, 'v-earlier');
      expect(pull.vaultKeyUpdatedAt, DateTime.utc(2026, 5, 3));
      expect(pull.records, isEmpty);
    });
  });

  test('media is stored by hash and downloads verified', () async {
    final source = File('${temp.path}/p.jpg')..writeAsStringSync('photo');
    final hash = md5Of('photo');

    expect(await backend.hasMedia(hash), isFalse);
    await backend.uploadMedia(hash, source, fileName: 'p.jpg');
    expect(await fake.backend().hasMedia(hash), isTrue);
    expect(fake.names, ['media-$hash']);

    final target = File('${temp.path}/out/p.jpg');
    await fake.backend().downloadMedia(hash, target);
    expect(target.readAsStringSync(), 'photo');
  });

  test('downloading missing media is a permanent file failure', () async {
    await expectLater(
      backend.downloadMedia('nope', File('${temp.path}/x')),
      throwsA(
        isA<SyncFileException>().having((e) => e.permanent, 'permanent', true),
      ),
    );
  });

  test('devices are written once each and listed', () async {
    final now = DateTime.utc(2026, 6, 1);
    await backend.putDevice(
      SyncDevice(id: 'a', name: 'Pixel', lastSyncAt: now),
    );
    await backend.putDevice(
      SyncDevice(id: 'a', name: 'Pixel', lastSyncAt: now),
    );
    await fake.backend().putDevice(
      SyncDevice(id: 'b', name: 'iPhone', lastSyncAt: now),
    );

    final devices = await backend.listDevices();

    expect(fake.names, ['device-a.json', 'device-b.json']);
    expect(
      {for (final d in devices) d.id: d.name},
      {'a': 'Pixel', 'b': 'iPhone'},
    );
  });

  group('legacy backup', () {
    setUp(() {
      fake.add(
        DriveSyncBackend.legacyJsonName,
        utf8.encode(
          jsonEncode([
            entry('e1', images: ['p.jpg', 'gone.jpg']).toJson(),
            entry('e2', images: ['copy.jpg']).toJson(),
          ]),
        ),
      );
      fake.add('p.jpg', utf8.encode('photo'));
      fake.add('copy.jpg', utf8.encode('photo')); // * Same content.
      fake.add('orphan.jpg', utf8.encode('unused'));
    });

    test('renames media to hash names without re-uploading', () async {
      final records = await backend.readLegacy();

      expect(records.map((r) => r.entry.id), ['e1', 'e2']);
      expect(records.first.media, {'p.jpg': md5Of('photo')});
      expect(records.last.media, {'copy.jpg': md5Of('photo')});
      expect(fake.requests.where((r) => r.startsWith('PUT')), isEmpty);
      expect(fake.names, contains('media-${md5Of('photo')}'));
    });

    test('finishLegacy removes the old JSON and leftover files', () async {
      await backend.readLegacy();
      await backend.finishLegacy();

      expect(fake.names, ['media-${md5Of('photo')}']);
      expect(await backend.readLegacy(), isEmpty);
    });

    test('finishLegacy keeps the owner file', () async {
      await backend.claim('alice');
      await backend.readLegacy();
      await backend.finishLegacy();

      expect(fake.names, [
        'media-${md5Of('photo')}',
        DriveSyncBackend.ownerName,
      ]);
    });
  });

  group('owner', () {
    test('an empty folder is claimed for the account', () async {
      await backend.claim('alice');

      expect(fake.names, [DriveSyncBackend.ownerName]);
      await fake.backend().claim('alice'); // * Same account: fine.
      expect(fake.names, [DriveSyncBackend.ownerName]);
    });

    test('a folder with sync files and no owner is claimed', () async {
      await backend.push(SyncRecord(entry('e1')));

      await fake.backend().claim('alice');

      expect(fake.names, contains(DriveSyncBackend.ownerName));
    });

    test('another account is refused', () async {
      await backend.claim('alice');

      await expectLater(
        fake.backend().claim('bob'),
        throwsA(isA<DriveOwnedByOther>()),
      );
      expect(fake.names, [DriveSyncBackend.ownerName]);
    });

    test('the owner file is never pulled as an entry', () async {
      await backend.claim('alice');
      await backend.push(SyncRecord(entry('e1')));

      final full = await fake.backend().pull(null);
      expect(full.records.map((r) => r.entry.id), ['e1']);
    });
  });
}
