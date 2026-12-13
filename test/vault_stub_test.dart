import 'dart:convert';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/vault/vault_crypto.dart';
import 'package:chirp_journal/services/vault/vault_stub.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

String teaDelta(List<String> lines) => jsonEncode([
  for (final line in lines) ...[
    {'insert': line},
    {
      'insert': '\n',
      if (line.startsWith('Update')) 'attributes': {'header': 3},
    },
  ],
]);

JournalModel full() => JournalModel(
  id: '1765600000000000',
  json: '[{"insert":"the secret\\n"}]',
  images: ['photo.jpg'],
  videos: ['clip.mp4'],
  audio: ['note.m4a'],
  labels: ['work'],
  latitude: 51.5,
  longitude: -0.1,
  address: 'London',
  timestamp: DateTime(2026, 12, 13, 9),
  lastBackup: DateTime(2026, 12, 13, 10),
  favorite: true,
  localChanges: true,
  updatedAt: DateTime(2026, 12, 13, 11),
  mood: 2,
  pinned: true,
  backgroundId: 'rain',
  promptId: 'p-12',
  privacyLevel: 2,
  feelings: ['angry'],
  kind: 'rant',
  people: ['Sam'],
);

final VaultMediaMap media = {
  'photo.jpg': (enc: 'v_${'a' * 32}.cjm', kind: Filetype.image),
  'clip.mp4': (enc: 'v_${'b' * 32}.cjm', kind: Filetype.video),
  'note.m4a': (enc: 'v_${'c' * 32}.cjm', kind: Filetype.audio),
};

void main() {
  late JournalCipher cipher;

  setUp(() async {
    cipher = await JournalCipher.fromJournalKey(newVaultKey());
  });

  test('seal then open gives the same entry and media map', () async {
    final opened = full();
    final sealed = await sealPayload(cipher, 'vault-1', opened, media);
    expect(sealed, startsWith('vault-1:'));
    expect(sealed, isNot(contains('secret')));
    expect(vaultIdOf(sealed), 'vault-1');

    final stub = makeStub(opened, sealed, media, DateTime(2026, 12, 14));
    final back = await openPayload(cipher, stub);
    final entry = back.entry;
    expect(entry.id, opened.id);
    expect(entry.json, opened.json);
    expect(entry.images, ['photo.jpg']);
    expect(entry.videos, ['clip.mp4']);
    expect(entry.audio, ['note.m4a']);
    expect(entry.labels, ['work']);
    expect(entry.latitude, 51.5);
    expect(entry.address, 'London');
    expect(entry.timestamp, opened.timestamp);
    expect(entry.favorite, isTrue);
    expect(entry.mood, 2);
    expect(entry.pinned, isTrue);
    expect(entry.backgroundId, 'rain');
    expect(entry.promptId, 'p-12');
    expect(entry.feelings, ['angry']);
    expect(entry.kind, 'rant');
    expect(entry.people, ['Sam']);
    expect(entry.privacyLevel, 2);
    expect(entry.sealed, isNull);
    expect(entry.updateDays, isEmpty);
    expect(entry.inVault, isTrue);
    expect(entry.hiddenByVault, isFalse);
    // The stub's change time, not the one sealed inside.
    expect(entry.updatedAt, DateTime(2026, 12, 14));
    expect(entry.lastBackup, isNull);
    expect(entry.localChanges, isNull);
    expect(back.media.keys, media.keys);
    for (final name in media.keys) {
      expect(back.media[name]!.enc, media[name]!.enc);
      expect(back.media[name]!.kind, media[name]!.kind);
    }
  });

  test('a payload sealed for one id does not open as another', () async {
    final sealed = await sealPayload(cipher, 'vault-1', full(), media);
    final stub = makeStub(full(), sealed, media, DateTime(2026, 12, 14))
      ..id = '1765600000000001';
    expect(
      () => openPayload(cipher, stub),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('another vault key does not open it', () async {
    final sealed = await sealPayload(cipher, 'vault-1', full(), media);
    final stub = makeStub(full(), sealed, media, DateTime(2026, 12, 14));
    final other = await JournalCipher.fromJournalKey(newVaultKey());
    expect(
      () => openPayload(other, stub),
      throwsA(isA<SecretBoxAuthenticationError>()),
    );
  });

  test('vaultIdOf is null without a prefix', () {
    expect(vaultIdOf('abc'), isNull);
    expect(vaultIdOf(':abc'), isNull);
  });

  test('makeStub keeps only id, timestamp, updatedAt, deletedAt, enc media '
      'and updateDays', () {
    final opened = full();
    final stub = makeStub(opened, 'vault-1:xyz', media, DateTime(2026, 12, 14));
    expect(stub.id, opened.id);
    expect(stub.timestamp, opened.timestamp);
    expect(stub.updatedAt, DateTime(2026, 12, 14));
    expect(stub.deletedAt, isNull);
    expect(stub.privacyLevel, 2);
    expect(stub.sealed, 'vault-1:xyz');
    expect(stub.isVaultStub, isTrue);
    expect(stub.hiddenByVault, isTrue);
    expect(stub.images, ['v_${'a' * 32}.cjm']);
    expect(stub.videos, ['v_${'b' * 32}.cjm']);
    expect(stub.audio, ['v_${'c' * 32}.cjm']);
    expect(stub.json, isNull);
    expect(stub.labels, isEmpty);
    expect(stub.latitude, isNull);
    expect(stub.longitude, isNull);
    expect(stub.address, isNull);
    expect(stub.lastBackup, isNull);
    expect(stub.localChanges, isNull);
    expect(stub.mood, isNull);
    expect(stub.feelings, isEmpty);
    expect(stub.people, isEmpty);
    expect(stub.kind, isNull);
    expect(stub.promptId, isNull);
    expect(stub.backgroundId, isNull);
    expect(stub.favorite, isFalse);
    expect(stub.pinned, isFalse);
    expect(stub.updateDays, isEmpty);
  });

  test('makeStub refuses media the map does not cover', () {
    final opened = full()..images = ['photo.jpg', 'new.jpg'];
    expect(
      () => makeStub(opened, 'vault-1:xyz', media, DateTime(2026, 12, 14)),
      throwsStateError,
    );
  });

  test('makeStub stores tea update days as yyyymmdd', () {
    final tea = JournalModel(
      id: '1765600000000000',
      timestamp: DateTime(2026, 12, 13, 9),
      kind: 'tea',
      privacyLevel: 2,
      json: teaDelta([
        'Gossip',
        'Update · 15 Dec 2026',
        'more',
        'Update · 2 Jan 2027',
      ]),
    );
    final stub = makeStub(tea, 'v:x', const {}, DateTime(2027, 1, 3));
    expect(stub.updateDays, [20261215, 20270102]);
  });
}
