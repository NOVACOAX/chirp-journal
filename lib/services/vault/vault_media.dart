import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/shared/variables.dart' show Filetype;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Vault media on disk. Each file is kept encrypted (`v_<32 hex>.cjm`, in
/// the same folder as plain media of its kind). While the vault is
/// unlocked, plain copies are decrypted under their original names so every
/// viewer works unchanged; [DecryptedMedia] records each one before it is
/// written, and they are deleted on lock and at start-up.

class VaultMediaException implements Exception {
  VaultMediaException(this.message);
  final String message;

  @override
  String toString() => 'VaultMediaException: $message';
}

/// A new name for an encrypted vault file.
String newEncryptedName() {
  final hex = randomBytes(
    16,
  ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return 'v_$hex.cjm';
}

/// The file [name] of [kind] in the media folders, or null when the media
/// folder isn't known yet.
File? vaultMediaFile(Filetype kind, String name) {
  final path = AppFunctions().getFilePath(type: kind, name: name);
  return path == null ? null : File(path);
}

Future<Digest> _md5(File file) => md5.bind(file.openRead()).first;

Future<void> _deleteQuietly(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } on FileSystemException {
    // * Gone or locked: nothing more to do.
  }
}

/// Encrypts [plain] into [target], then checks that [target] decrypts to
/// the same bytes. On any failure [target] is deleted and a
/// [VaultMediaException] thrown; [plain] is never touched.
Future<void> encryptChecked(JournalCipher c, File plain, File target) async {
  final check = File('${target.path}.check');
  try {
    if (!await plain.exists()) {
      throw VaultMediaException('No file to encrypt: ${plain.path}');
    }
    await c.encryptFile(plain, target);
    await c.decryptFile(target, check);
    if (await _md5(plain) != await _md5(check)) {
      throw VaultMediaException('Encrypted copy does not match');
    }
  } catch (e) {
    await _deleteQuietly(target);
    if (e is VaultMediaException) rethrow;
    throw VaultMediaException('$e');
  } finally {
    await _deleteQuietly(check);
  }
}

/// Deletes [file] and everything made from it: its thumbnails (current and
/// legacy), a half-written decrypted copy, and a video's cached frame.
/// Never throws.
Future<void> deleteMediaAndDerived(File file, Filetype kind) async {
  final path = file.path;
  for (final derived in [
    file,
    File('$path.vaultpart'),
    File(AppFunctions().thumbnailPathFor(path)),
    File('${AppFunctions().thumbnailPathFor(path)}.partial'),
    File('${path}_150_resized.png'),
  ]) {
    await _deleteQuietly(derived);
  }
  AppFunctions().forgetThumbnail(path);
  if (kind == Filetype.video) {
    await AppFunctions().deleteVideoThumbnail(file.uri.pathSegments.last);
  }
}

/// The plain copies of vault media on disk, by name, kept in secure
/// storage per account so a killed app still deletes them at start-up.
class DecryptedMedia {
  DecryptedMedia._();

  static const _storage = FlutterSecureStorage();
  static String? _uid;
  static Future<void>? _tail;

  /// The account whose list [track], [untrack] and [wipe] use.
  static void useAccount(String? uid) => _uid = uid;

  static String get _key => 'vault_decrypted_${_uid ?? ''}';

  /// Forgets the chain of earlier edits. Widget tests each run in their own
  /// fake-time zone, and a chain left from another test never moves on.
  @visibleForTesting
  static void resetChain() => _tail = null;

  /// Runs [edit] after every earlier edit, so no write is lost.
  static Future<T> _serial<T>(Future<T> Function() edit) {
    final previous = _tail ?? Future<void>.value();
    final next = previous.then((_) => edit());
    _tail = next.then<void>((_) {}, onError: (_) {});
    return next;
  }

  static Future<List<({String name, Filetype kind})>> _read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [
        for (final item in decoded)
          if (item is Map &&
              item['name'] is String &&
              Filetype.values.asNameMap()[item['kind']] != null)
            (
              name: item['name'] as String,
              kind: Filetype.values.asNameMap()[item['kind']]!,
            ),
      ];
    } on FormatException {
      return [];
    }
  }

  static Future<void> _write(List<({String name, Filetype kind})> items) =>
      items.isEmpty
      ? _storage.delete(key: _key)
      : _storage.write(
          key: _key,
          value: jsonEncode([
            for (final item in items)
              {'name': item.name, 'kind': item.kind.name},
          ]),
        );

  /// Every plain copy on the list.
  static Future<List<({String name, Filetype kind})>> tracked() =>
      _serial(_read);

  /// Records [name] before its plain copy is written.
  static Future<void> track(String name, Filetype kind) => _serial(() async {
    final items = await _read();
    if (items.any((i) => i.name == name)) return;
    await _write([...items, (name: name, kind: kind)]);
  });

  /// Forgets [name] without deleting it (it left the vault).
  static Future<void> untrack(String name) => _serial(() async {
    final items = await _read();
    await _write([
      for (final i in items)
        if (i.name != name) i,
    ]);
  });

  /// Deletes every plain copy on the list, except names in [keep] (files a
  /// plain entry on this phone still lists), then empties the list.
  static Future<void> wipe({Set<String> keep = const {}}) => _serial(() async {
    final items = await _read();
    for (final item in items) {
      if (keep.contains(item.name)) continue;
      final file = vaultMediaFile(item.kind, item.name);
      if (file != null) await deleteMediaAndDerived(file, item.kind);
    }
    await _write([]);
  });

  /// At start-up: deletes copies a killed session left for [uid].
  static Future<void> sweepOnStart(String uid, {Set<String> keep = const {}}) {
    useAccount(uid);
    return wipe(keep: keep);
  }
}

typedef VaultMediaItem = ({String plain, String enc, Filetype kind});

/// Decrypts vault media while the vault is unlocked: photos, then voice
/// notes, in the background one at a time; a video only when something
/// asks for it with [ready].
class VaultMediaQueue {
  VaultMediaQueue._();

  static JournalCipher? _cipher;
  static int _generation = 0;
  static final Map<String, VaultMediaItem> _pending = {};
  static final List<String> _order = [];
  static final Map<String, Completer<void>> _waiters = {};
  static bool _running = false;
  static Completer<void>? _idle;

  /// Called with each plain name once it is on disk.
  @visibleForTesting
  static void Function(String plain)? onDecrypted;

  /// Starts decrypting [items] with [c], replacing anything queued before.
  static void start(JournalCipher c, Iterable<VaultMediaItem> items) {
    cancel();
    _cipher = c;
    final all = items.toList();
    for (final item in all) {
      _pending[item.plain] = item;
    }
    _order
      ..addAll([
        for (final i in all)
          if (i.kind == Filetype.image) i.plain,
      ])
      ..addAll([
        for (final i in all)
          if (i.kind == Filetype.audio) i.plain,
      ]);
    _pump();
  }

  /// Adds [items] to the running queue (media of an entry sealed after the
  /// vault was unlocked).
  static void add(Iterable<VaultMediaItem> items) {
    if (_cipher == null) return;
    for (final item in items) {
      if (_pending.containsKey(item.plain)) continue;
      _pending[item.plain] = item;
      if (item.kind != Filetype.video) _order.add(item.plain);
    }
    _pump();
  }

  /// Whether the queue was started and not cancelled since.
  static bool get isRunning => _cipher != null;

  /// Whether [plain] is vault media not decrypted yet.
  static bool isPending(String plain) => _pending.containsKey(plain);

  /// Completes once [plain] is on disk (at once if it isn't vault media),
  /// or once the vault locks.
  static Future<void> ready(String plain) {
    if (!_pending.containsKey(plain)) return Future.value();
    _order
      ..remove(plain)
      ..insert(0, plain);
    final waiter = _waiters.putIfAbsent(plain, Completer<void>.new);
    _pump();
    return waiter.future;
  }

  /// Completes when the queue has nothing it is working on.
  @visibleForTesting
  static Future<void> get idle =>
      _running ? _idle!.future : Future<void>.value();

  /// Stops at once (the vault locked). A file being decrypted is thrown
  /// away rather than written.
  static void cancel() {
    _generation++;
    _cipher = null;
    _pending.clear();
    _order.clear();
    for (final waiter in _waiters.values) {
      waiter.complete();
    }
    _waiters.clear();
  }

  static Future<void> _pump() async {
    if (_running) return;
    _running = true;
    _idle = Completer<void>();
    final generation = _generation;
    try {
      while (generation == _generation && _order.isNotEmpty) {
        final plain = _order.removeAt(0);
        final item = _pending[plain];
        if (item == null) continue;
        try {
          await _decrypt(item, generation);
        } catch (e) {
          debugPrint('Could not decrypt vault media: $e');
        }
        if (generation != _generation) break;
        _pending.remove(plain);
        onDecrypted?.call(plain);
        _waiters.remove(plain)?.complete();
      }
    } finally {
      _running = false;
      _idle?.complete();
      if (generation != _generation && _order.isNotEmpty) _pump();
    }
  }

  static Future<void> _decrypt(VaultMediaItem item, int generation) async {
    final cipher = _cipher;
    final target = vaultMediaFile(item.kind, item.plain);
    final source = vaultMediaFile(item.kind, item.enc);
    if (cipher == null || target == null || source == null) return;
    await DecryptedMedia.track(item.plain, item.kind);
    if (generation != _generation) return;
    if (await target.exists()) return;
    if (!await source.exists()) {
      debugPrint('Vault media missing: ${item.enc}');
      return;
    }
    final part = File('${target.path}.vaultpart');
    try {
      await cipher.decryptFile(source, part);
    } catch (_) {
      await _deleteQuietly(part);
      rethrow;
    }
    // * Checked and renamed with no await between, so a lock that wiped
    // * the copies can't be followed by a plain file appearing.
    if (generation != _generation) {
      try {
        part.deleteSync();
      } on FileSystemException {
        // * Deleted at the next wipe or start-up.
      }
      return;
    }
    part.renameSync(target.path);
  }
}
