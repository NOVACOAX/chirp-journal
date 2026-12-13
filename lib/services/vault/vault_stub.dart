import 'dart:convert';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/journal_import.dart';
import 'package:chirp_journal/services/streaks.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/shared/variables.dart' show Filetype;

/// Sealing a vault entry into its stub and opening it again.
///
/// A stub keeps readable only what sync, tombstones and the streak need:
/// id, timestamp, updatedAt, deletedAt, its encrypted media names and its
/// tea update days. Everything else is in `sealed`: `"<vaultId>:<base64>"`,
/// AES-GCM with the vault key, bound to the entry id.

/// Plain media name → its encrypted file name and kind.
typedef VaultMediaMap = Map<String, ({String enc, Filetype kind})>;

const _payloadFormat = 1;

/// Fields never sealed: per-phone backup bookkeeping and the stub's own.
const _unsealedKeys = {'lastBackup', 'localChanges', 'sealed', 'updateDays'};

/// [opened] and its [media] map sealed for [vaultId].
Future<String> sealPayload(
  JournalCipher c,
  String vaultId,
  JournalModel opened,
  VaultMediaMap media,
) async {
  final entry = opened.toJson()
    ..removeWhere((key, _) => _unsealedKeys.contains(key));
  final payload = {
    'format': _payloadFormat,
    'entry': entry,
    'media': {
      for (final e in media.entries)
        e.key: {'enc': e.value.enc, 'kind': e.value.kind.name},
    },
  };
  final sealed = await c.sealRecord(
    opened.id!,
    utf8.encode(jsonEncode(payload)),
  );
  return '$vaultId:$sealed';
}

/// The vault id a stub was sealed for, or null when [sealed] has none.
String? vaultIdOf(String sealed) {
  final cut = sealed.indexOf(':');
  return cut <= 0 ? null : sealed.substring(0, cut);
}

/// Opens [stub]. The entry keeps the stub's id, timestamp and updatedAt,
/// is in the vault (`privacyLevel` 2) and has no `sealed`. Throws
/// `SecretBoxAuthenticationError` if the stub was altered or belongs to
/// another entry, and [FormatException] if the payload can't be read.
Future<({JournalModel entry, VaultMediaMap media})> openPayload(
  JournalCipher c,
  JournalModel stub,
) async {
  final sealed = stub.sealed;
  final id = stub.id;
  if (sealed == null || id == null) {
    throw const FormatException('Not a vault stub');
  }
  final cut = sealed.indexOf(':');
  final plain = await c.openRecord(id, sealed.substring(cut + 1));
  final payload = jsonDecode(utf8.decode(plain));
  if (payload is! Map || payload['format'] != _payloadFormat) {
    throw const FormatException('Unknown vault payload');
  }
  final entry = chirpEntryFromJson(payload['entry']);
  if (entry == null) throw const FormatException('Vault payload has no entry');
  entry
    ..id = id
    ..timestamp = stub.timestamp
    ..updatedAt = stub.updatedAt
    ..deletedAt = stub.deletedAt
    ..privacyLevel = 2
    ..sealed = null
    ..updateDays = []
    ..lastBackup = null
    ..localChanges = null;

  final media = <String, ({String enc, Filetype kind})>{};
  final rawMedia = payload['media'];
  if (rawMedia is Map) {
    for (final e in rawMedia.entries) {
      final value = e.value;
      if (e.key is! String || value is! Map) continue;
      final enc = value['enc'];
      final kind = Filetype.values.asNameMap()[value['kind']];
      if (enc is! String || kind == null) continue;
      media[e.key as String] = (enc: enc, kind: kind);
    }
  }
  return (entry: entry, media: media);
}

/// The stub written for [opened]: sealed as [sealed], media listed by
/// their encrypted names from [media], changed at [updatedAt]. Throws
/// [StateError] when [opened] lists media [media] doesn't cover, so a stub
/// never loses track of a file.
JournalModel makeStub(
  JournalModel opened,
  String sealed,
  VaultMediaMap media,
  DateTime updatedAt,
) {
  List<String> enc(List<String>? names) => [
    for (final name in names ?? const <String>[])
      media[name]?.enc ?? (throw StateError('No vault copy of $name')),
  ];
  return JournalModel(
    id: opened.id,
    timestamp: opened.timestamp,
    updatedAt: updatedAt,
    deletedAt: opened.deletedAt,
    privacyLevel: 2,
    sealed: sealed,
    images: enc(opened.images),
    videos: enc(opened.videos),
    audio: enc(opened.audio),
    labels: [],
    updateDays: opened.isTea
        ? [for (final day in teaUpdateDays(opened.json)) dayNumber(day)]
        : const [],
  );
}
