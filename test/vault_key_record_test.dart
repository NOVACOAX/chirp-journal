import 'package:chirp_journal/services/vault/vault_key_record.dart';
import 'package:flutter_test/flutter_test.dart';

VaultKeyRecord record(
  String id, {
  required DateTime created,
  DateTime? updated,
}) => VaultKeyRecord(
  vaultId: id,
  createdAt: created,
  updatedAt: updated ?? created,
  pinSalt: List.filled(16, 7),
  pinIterations: 600000,
  pinWrapped: 'pin-$id',
  recoveryWrapped: 'rec-$id',
);

void main() {
  test('VaultKeyRecord json round trip', () {
    final r = record(
      'v1',
      created: DateTime.utc(2026, 12, 1, 9),
      updated: DateTime.utc(2026, 12, 2, 10),
    );
    final json = r.toJson();
    expect(json['format'], 1);
    expect(json['kind'], 'vault-key');
    expect(json['pin'], isA<Map>());
    expect(json['recovery'], isA<Map>());
    final back = VaultKeyRecord.fromJson(json)!;
    expect(back.vaultId, 'v1');
    expect(back.createdAt, DateTime.utc(2026, 12, 1, 9));
    expect(back.updatedAt, DateTime.utc(2026, 12, 2, 10));
    expect(back.pinSalt, List.filled(16, 7));
    expect(back.pinIterations, 600000);
    expect(back.pinWrapped, 'pin-v1');
    expect(back.recoveryWrapped, 'rec-v1');
  });

  test('fromJson of other kinds and broken records is null', () {
    final good = record('v1', created: DateTime.utc(2026)).toJson();
    expect(VaultKeyRecord.fromJson(null), isNull);
    expect(VaultKeyRecord.fromJson('x'), isNull);
    expect(VaultKeyRecord.fromJson({...good, 'kind': 'stats-letgo'}), isNull);
    expect(VaultKeyRecord.fromJson({...good, 'format': 2}), isNull);
    expect(VaultKeyRecord.fromJson({...good, 'pin': null}), isNull);
    expect(VaultKeyRecord.fromJson({...good, 'vaultId': ''}), isNull);
    expect(VaultKeyRecord.fromJson({...good, 'createdAt': 'soon'}), isNull);
    expect(
      VaultKeyRecord.fromJson({
        ...good,
        'pin': {'salt': 'AAAA', 'iterations': 'many', 'wrapped': 'x'},
      }),
      isNull,
    );
  });

  test('pickVaultKey: earlier createdAt wins, then later updatedAt, then '
      'smaller id', () {
    final early = record('b', created: DateTime.utc(2026, 1, 1));
    final late = record('a', created: DateTime.utc(2026, 1, 2));
    expect(pickVaultKey(early, late), same(early));
    expect(pickVaultKey(late, early), same(early));

    final changed = record(
      'b',
      created: DateTime.utc(2026, 1, 1),
      updated: DateTime.utc(2026, 3, 1),
    );
    expect(pickVaultKey(early, changed), same(changed));
    expect(pickVaultKey(changed, early), same(changed));

    final twinA = record('a', created: DateTime.utc(2026, 1, 1));
    expect(pickVaultKey(early, twinA), same(twinA));
    expect(pickVaultKey(twinA, early), same(twinA));

    expect(pickVaultKey(null, early), same(early));
    expect(pickVaultKey(early, null), same(early));
    expect(pickVaultKey(null, null), isNull);
  });

  test('the record id is vault-key', () {
    expect(vaultKeyRecordId, 'vault-key');
  });
}
