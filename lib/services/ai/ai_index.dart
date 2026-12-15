import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:hive/hive.dart';

/// An entry's embedding vectors, one per text chunk.
class EntryVectors {
  const EntryVectors({
    required this.entryId,
    required this.updatedAt,
    required this.modelId,
    required this.chunks,
  });

  final String entryId;
  final DateTime updatedAt;
  final String modelId;
  final List<Float32List> chunks;
}

/// What Mirage saw in one photo or video.
class MediaLabels {
  const MediaLabels({
    required this.fileName,
    required this.caption,
    required this.objects,
    required this.vector,
  });

  final String fileName;
  final String caption;
  final List<String> objects;
  final Float32List vector;
}

Uint8List _bytes(Float32List v) =>
    Uint8List.fromList(v.buffer.asUint8List(v.offsetInBytes, v.lengthInBytes));

Float32List _floats(Object? b) =>
    Uint8List.fromList(b as List<int>).buffer.asFloat32List();

/// The on-device AI index, per account: `ai_index_<uid>` for the journal,
/// and `ai_vault_index_<uid>` for vault entries, encrypted with a key made
/// from the vault key and open only while the vault is.
class AiIndex {
  static AiIndex? _instance;
  static AiIndex get instance => _instance ??= AiIndex();
  static set instance(AiIndex i) => _instance = i;

  String? _uid;
  Box<dynamic>? _main;
  Box<dynamic>? _vault;
  Future<void>? _vaultClosing;
  final _cache = <bool, Map<String, EntryVectors>>{false: {}, true: {}};
  final _media = <bool, Map<String, MediaLabels>>{false: {}, true: {}};

  bool get isOpen => _main != null;
  bool get vaultOpen => _vault != null;

  Future<void> open(String uid) async {
    await close();
    _uid = uid;
    _main = await Hive.openBox<dynamic>('ai_index_$uid');
    _load(false);
  }

  Future<void> close() async {
    dropVault();
    await _vaultClosing;
    final main = _main;
    _main = null;
    _uid = null;
    _cache[false]!.clear();
    _media[false]!.clear();
    await main?.close();
  }

  Future<void> openVault(List<int> key) async {
    final uid = _uid;
    if (uid == null || _vault != null) return;
    await _vaultClosing;
    final derived = sha256.convert([...key, ...utf8.encode('chirp-ai-index')]);
    _vault = await Hive.openBox<dynamic>(
      'ai_vault_index_$uid',
      encryptionCipher: HiveAesCipher(derived.bytes),
    );
    _load(true);
  }

  /// Forgets the vault's vectors (the vault locked).
  void dropVault() {
    final v = _vault;
    _vault = null;
    _cache[true]!.clear();
    _media[true]!.clear();
    if (v != null) _vaultClosing = v.close();
  }

  void _load(bool vault) {
    final box = vault ? _vault : _main;
    if (box == null) return;
    for (final key in box.keys.cast<String>()) {
      final r = box.get(key) as Map;
      if (key.startsWith('e:')) {
        final id = key.substring(2);
        _cache[vault]![id] = EntryVectors(
          entryId: id,
          updatedAt: DateTime.fromMillisecondsSinceEpoch(r['u'] as int),
          modelId: r['m'] as String,
          chunks: [for (final c in r['c'] as List) _floats(c)],
        );
      } else if (key.startsWith('m:')) {
        final name = key.substring(2);
        _media[vault]![name] = MediaLabels(
          fileName: name,
          caption: r['c'] as String,
          objects: List<String>.from(r['o'] as List),
          vector: _floats(r['v']),
        );
      }
    }
  }

  /// Every indexed entry: the journal's, and the vault's while open.
  Iterable<EntryVectors> get entries => [
    ..._cache[false]!.values,
    ..._cache[true]!.values,
  ];

  Iterable<MediaLabels> get media => [
    ..._media[false]!.values,
    ..._media[true]!.values,
  ];

  Iterable<String> get mainEntryIds => _cache[false]!.keys;

  Iterable<String> entryIds({required bool vault}) => _cache[vault]!.keys;

  EntryVectors? vectorsFor(String id, {required bool vault}) =>
      _cache[vault]![id];

  MediaLabels? mediaFor(String name, {required bool vault}) =>
      _media[vault]![name];

  Box<dynamic>? _box(bool vault) => vault ? _vault : _main;

  Future<void> putEntry(EntryVectors v, {required bool vault}) async {
    final box = _box(vault);
    if (box == null) return;
    _cache[vault]![v.entryId] = v;
    await box.put('e:${v.entryId}', {
      'u': v.updatedAt.millisecondsSinceEpoch,
      'm': v.modelId,
      'c': [for (final c in v.chunks) _bytes(c)],
    });
  }

  Future<void> putMedia(MediaLabels m, {required bool vault}) async {
    final box = _box(vault);
    if (box == null) return;
    _media[vault]![m.fileName] = m;
    await box.put('m:${m.fileName}', {
      'c': m.caption,
      'o': m.objects,
      'v': _bytes(m.vector),
    });
  }

  Future<void> removeEntries(
    Iterable<String> ids, {
    required bool vault,
  }) async {
    final box = _box(vault);
    if (box == null) return;
    final list = ids.toList();
    for (final id in list) {
      _cache[vault]!.remove(id);
    }
    await box.deleteAll([for (final id in list) 'e:$id']);
  }

  Future<void> removeMedia(
    Iterable<String> names, {
    required bool vault,
  }) async {
    final box = _box(vault);
    if (box == null) return;
    final list = names.toList();
    for (final n in list) {
      _media[vault]!.remove(n);
    }
    await box.deleteAll([for (final n in list) 'm:$n']);
  }
}
