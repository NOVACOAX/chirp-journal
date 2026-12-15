import 'dart:async';
import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/ai/ai_downloads.dart';
import 'package:chirp_journal/services/ai/ai_index.dart';
import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/device_check.dart';
import 'package:chirp_journal/services/ai/personas.dart';
import 'package:chirp_journal/services/ai/smart_search.dart';
import 'package:chirp_journal/services/ai/text_chunks.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/services/video_native.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

/// What Mirage sees in [name], one of [entry]'s photos or videos.
typedef DescribeMedia =
    Future<MediaCaption?> Function(
      JournalModel entry,
      String name, {
      required bool video,
    });

class _Stopped implements Exception {}

/// Keeps the [AiIndex] up to date in the background: embeds new and
/// changed entries and describes their media, ten entries at a time,
/// waiting while Nib chats or the mic listens.
class AiIndexer {
  AiIndexer({
    AiService? ai,
    AiIndex? index,
    List<JournalModel> Function()? entries,
    String Function()? modelId,
    Future<bool> Function()? ready,
    DescribeMedia? describeMedia,
    Future<void> Function()? afterPass,
  }) : _aiOverride = ai,
       _afterPass = afterPass,
       _indexOverride = index,
       _entries = entries ?? (() => journalEntriesList),
       _modelId = modelId ?? (() => aiModel('embed').sha256.substring(0, 12)),
       _ready = ready ?? smartSearchReady,
       _describe = describeMedia ?? describeMediaFile;

  static AiIndexer? _instance;
  static AiIndexer get instance => _instance ??= AiIndexer();
  static set instance(AiIndexer i) => _instance = i;

  static const batch = 10;

  final AiService? _aiOverride;
  final AiIndex? _indexOverride;
  final List<JournalModel> Function() _entries;
  final String Function() _modelId;
  final Future<bool> Function() _ready;
  final DescribeMedia _describe;
  final Future<void> Function()? _afterPass;

  AiService get _ai => _aiOverride ?? AiService.instance;
  AiIndex get _index => _indexOverride ?? AiIndex.instance;

  Timer? _debounce;
  Future<void>? _running;
  bool _again = false;
  bool _paused = false;

  /// Bumped by [stop]: a run started before it ends at its next step.
  int _gen = 0;
  Completer<void>? _resumed;
  Completer<void>? _pauseAck;

  /// Names for people pages: with people pages on, the chat model here
  /// and the battery not low.
  static Future<void> _findNames(bool Function() keepGoing) async {
    try {
      final store = PersonaStore.instance;
      if (!AiSettings.enabled || !AiSettings.personas || !store.isOpen) return;
      if (!await AiDownloads.instance.downloader.isReady(aiModel('chat'))) {
        return;
      }
      if (await batteryLow()) return;
      await findNames(
        entries: journalEntriesList,
        store: store,
        keepGoing: keepGoing,
      );
    } catch (e) {
      debugPrint('Finding names failed: $e');
    }
  }

  /// Runs in 2 s, restarting the wait on each call (the editor saves often).
  void schedule() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 2), runNow);
  }

  /// Runs now, or once more after the run in progress.
  Future<void> runNow() {
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _run().whenComplete(() {
      _running = null;
      final ack = _pauseAck;
      if (ack != null && !ack.isCompleted) ack.complete();
    });
  }

  /// Stops between batches; completes once stopped.
  Future<void> pause() async {
    _paused = true;
    if (_running == null) return;
    await (_pauseAck ??= Completer<void>()).future;
  }

  void resume() {
    _paused = false;
    _pauseAck = null;
    _resumed?.complete();
    _resumed = null;
  }

  /// Cancels a waiting run (sign-out, AI off).
  void cancel() => _debounce?.cancel();

  /// Ends the run in progress at its next step (sign-out) and completes
  /// once it has ended. A later [runNow] starts afresh.
  Future<void> stop() async {
    _debounce?.cancel();
    _gen++;
    _again = false;
    final running = _running;
    final wasPaused = _paused;
    if (wasPaused) resume();
    if (running != null) await running;
    _paused = wasPaused;
  }

  void _checkGen(int gen) {
    if (gen != _gen) throw _Stopped();
  }

  Future<void> _gate(int gen) async {
    _checkGen(gen);
    while (_paused || _ai.busy) {
      final ack = _pauseAck;
      if (ack != null && !ack.isCompleted) ack.complete();
      if (_paused) {
        await (_resumed ??= Completer<void>()).future;
      } else {
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      _checkGen(gen);
    }
    _checkGen(gen);
  }

  Future<void> _run() async {
    do {
      _again = false;
      final gen = _gen;
      try {
        await _pass(gen);
        await _gate(gen);
        _checkGen(gen);
        await (_afterPass ?? () => _findNames(() => gen == _gen))();
      } on _Stopped {
        return;
      } catch (e) {
        debugPrint('AI index run failed: $e');
        return;
      }
    } while (_again);
  }

  static bool _eligible(JournalModel e) =>
      e.id != null &&
      !e.isDeleted &&
      !e.isClip &&
      !e.waitingForVault &&
      e.sealed == null;

  Future<void> _pass(int gen) async {
    if (!_index.isOpen || !await _ready()) return;
    final model = _modelId();
    // * Vault entries never go to the writer's server: leave them, and what
    // * this phone worked out about them before, alone.
    final vaultOpen = _index.vaultOpen && !await _ai.embedsOnServer();
    final seen = {false: <String>{}, true: <String>{}};
    final files = {false: <String>{}, true: <String>{}};
    final todo = <JournalModel>[];
    for (final e in _entries().where(_eligible)) {
      final vault = e.inVault;
      if (vault && !vaultOpen) continue;
      seen[vault]!.add(e.id!);
      files[vault]!.addAll([...?e.images, ...?e.videos]);
      final had = _index.vectorsFor(e.id!, vault: vault);
      if (had != null && had.modelId == model && had.updatedAt == _stamp(e)) {
        continue;
      }
      todo.add(e);
    }
    for (final vault in [false, true]) {
      if (vault && !vaultOpen) continue;
      final gone = _index
          .entryIds(vault: vault)
          .where((id) => !seen[vault]!.contains(id))
          .toList();
      if (gone.isNotEmpty) await _index.removeEntries(gone, vault: vault);
      final goneMedia = _index.media
          .map((m) => m.fileName)
          .where(
            (n) =>
                _index.mediaFor(n, vault: vault) != null &&
                !files[vault]!.contains(n),
          )
          .toList();
      if (goneMedia.isNotEmpty) {
        await _index.removeMedia(goneMedia, vault: vault);
      }
    }
    for (var i = 0; i < todo.length; i += batch) {
      await _gate(gen);
      final end = i + batch < todo.length ? i + batch : todo.length;
      for (final e in todo.sublist(i, end)) {
        _checkGen(gen);
        await _indexOne(e, model);
      }
      await Future<void>.delayed(Duration.zero);
    }
  }

  static DateTime _stamp(JournalModel e) => e.updatedAt;

  Future<Float32List> _embed(String text, {required bool vault}) async {
    final v = await _ai.embed('passage: $text', private: vault);
    if (v == null) throw _Stopped();
    return v;
  }

  Future<void> _indexOne(JournalModel e, String model) async {
    final vault = e.inVault;
    if (vault && !_index.vaultOpen) return;
    for (final name in e.images ?? const <String>[]) {
      await _caption(e, name, video: false, vault: vault);
    }
    for (final name in e.videos ?? const <String>[]) {
      await _caption(e, name, video: true, vault: vault);
    }
    final chunks = [
      for (final c in chunkText(indexTextOf(e, _index)))
        await _embed(c, vault: vault),
    ];
    await _index.putEntry(
      EntryVectors(
        entryId: e.id!,
        updatedAt: _stamp(e),
        modelId: model,
        chunks: chunks,
      ),
      vault: vault,
    );
  }

  Future<String> _caption(
    JournalModel e,
    String name, {
    required bool video,
    required bool vault,
  }) async {
    final had = _index.mediaFor(name, vault: vault);
    if (had != null) return had.caption;
    MediaCaption? seen;
    try {
      seen = await _describe(e, name, video: video);
    } catch (err) {
      debugPrint('Could not describe $name: $err');
    }
    if (seen == null) return '';
    final text = [seen.caption, ...seen.objects].join(', ');
    await _index.putMedia(
      MediaLabels(
        fileName: name,
        caption: seen.caption,
        objects: seen.objects,
        vector: await _embed(text, vault: vault),
      ),
      vault: vault,
    );
    return seen.caption;
  }
}

/// All the text the index reads for [e]: [entryIndexText] plus the
/// captions of its photos and videos already in [index]. Chunks of it line
/// up with the entry's stored vectors.
String indexTextOf(JournalModel e, AiIndex index) {
  final vault = e.inVault;
  return [
    entryIndexText(SearchSource.fromEntry(e)),
    for (final name in [...?e.images, ...?e.videos])
      ?index.mediaFor(name, vault: vault)?.caption,
  ].where((t) => t.isNotEmpty).join('\n');
}

/// The app's [DescribeMedia]: the stored file (a video's first frame),
/// shrunk and handed to Mirage. Vault media waits to be decrypted.
Future<MediaCaption?> describeMediaFile(
  JournalModel entry,
  String name, {
  required bool video,
}) async {
  final dir = appData.value.directory;
  if (dir == null) return null;
  if (entry.inVault) {
    await VaultMediaQueue.ready(name).timeout(const Duration(seconds: 30));
  }
  var path = '$dir/media/${video ? 'videos' : 'images'}/$name';
  File? frame;
  if (video) {
    final tmp = await getTemporaryDirectory();
    frame = File('${tmp.path}/ai_frame_${name.hashCode}.jpg');
    path = await VideoNative.firstFrame(path, frame.path);
  }
  try {
    if (!File(path).existsSync()) return null;
    final rgb = await compute(_rgb, path);
    if (rgb == null) return null;
    return AiService.instance.describe(rgb.bytes, rgb.w, rgb.h);
  } finally {
    if (frame != null && frame.existsSync()) frame.deleteSync();
  }
}

/// The image at [path] as RGB bytes, no side longer than 512 px.
({Uint8List bytes, int w, int h})? _rgb(String path) {
  final decoded = img.decodeImage(File(path).readAsBytesSync());
  if (decoded == null) return null;
  final oriented = img.bakeOrientation(decoded);
  final small = oriented.width >= oriented.height
      ? (oriented.width > 512 ? img.copyResize(oriented, width: 512) : oriented)
      : (oriented.height > 512
            ? img.copyResize(oriented, height: 512)
            : oriented);
  return (
    bytes: small.getBytes(order: img.ChannelOrder.rgb),
    w: small.width,
    h: small.height,
  );
}
