import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/sync/server_client.dart';
import 'package:chirp_journal/services/sync/server_sync_backend.dart';
import 'package:chirp_journal/services/sync/sync_backend.dart';
import 'package:chirp_journal/services/vault/vault_key_record.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Enough of the server's records API for [ServerSyncBackend].
class FakeServer {
  final records = <String, Map<String, dynamic>>{};
  final locked = <String, bool>{};

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    if (path == '/v1/records' && request.method == 'GET') {
      return http.Response(
        jsonEncode({
          'records': records.values.toList(),
          'cursor': '${records.length}',
          'more': false,
        }),
        200,
      );
    }
    final match = RegExp(r'^/v1/records/(.+)$').firstMatch(path);
    if (match != null && request.method == 'PUT') {
      final id = match.group(1)!;
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      records[id] = {
        'id': id,
        'updatedAt': body['updatedAt'],
        'data': body['data'],
      };
      locked[id] = body['locked'] as bool;
      return http.Response('{}', 200);
    }
    return http.Response('unexpected $path', 500);
  }
}

void main() {
  late FakeServer server;
  late ServerSyncBackend backend;
  late JournalCipher cipher;

  setUp(() async {
    server = FakeServer();
    cipher = await JournalCipher.fromJournalKey(List.filled(32, 7));
    backend = ServerSyncBackend(
      ServerClient(
        Uri.parse('https://chirp.test'),
        client: MockClient(server.handle),
        token: 't',
      ),
      cipher,
      tempDir: Directory.systemTemp,
    );
  });

  test('vault key is pushed locked and read back', () async {
    final record = VaultKeyRecord(
      vaultId: 'v1',
      createdAt: DateTime.utc(2026, 5, 1),
      updatedAt: DateTime.utc(2026, 5, 1),
      pinSalt: List.filled(16, 1),
      pinIterations: 1000,
      pinWrapped: 'w',
      recoveryWrapped: 'r',
    );
    await backend.pushVaultKey(
      vaultKeyPayload(record, DateTime.utc(2026, 5, 2)),
      DateTime.utc(2026, 5, 2),
    );
    await backend.push(
      SyncRecord(
        JournalModel(
          id: 'e1',
          json: 'hi',
          timestamp: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 5, 1),
        ),
      ),
    );

    final id = cipher.recordId(vaultKeyRecordId);
    expect(server.locked[id], isTrue);
    expect(server.records[id]!['data'], isNot(contains('vault-key')));
    expect(
      server.records[id]!['updatedAt'],
      DateTime.utc(2026, 5, 2).millisecondsSinceEpoch,
    );

    final pull = await backend.pull(null);
    expect(pull.vaultKey!.vaultId, 'v1');
    expect(pull.vaultKeyUpdatedAt, DateTime.utc(2026, 5, 2));
    expect([for (final r in pull.records) r.entry.id], ['e1']);
  });

  test('a stub is pushed locked', () async {
    await backend.push(
      SyncRecord(
        JournalModel(
          id: 's',
          timestamp: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 5, 1),
          privacyLevel: 2,
          sealed: 'v1:abc',
        ),
      ),
    );
    expect(server.locked[cipher.recordId('s')], isTrue);
  });
}
