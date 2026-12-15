import 'dart:async';
import 'dart:convert';

import 'package:chirp_journal/services/ai/ai_backend.dart';
import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/model_downloader.dart';
import 'package:chirp_journal/services/ai/server_ai.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

export 'package:chirp_journal/services/ai/ai_backend.dart'
    show AiBackendError, ChatMessage;

enum AiState { off, notDownloaded, ready, loading, busy, error }

/// The writer switched AI off (Settings › AI).
class AiOff implements Exception {}

/// The model [modelId] isn't downloaded.
class AiNotReady implements Exception {
  AiNotReady(this.modelId);
  final String modelId;
}

/// What Mirage saw in a photo.
class MediaCaption {
  const MediaCaption(this.caption, this.objects);
  final String caption;
  final List<String> objects;

  /// From Mirage's JSON: the caption is the main clause of its reasoning
  /// (`lang: en | <caption> | …`), the objects are the scene setting and the
  /// names of objects and regions.
  static MediaCaption? fromJson(String raw) {
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final parts = '${j['reasoning'] ?? ''}'.split('|');
      final setting = (j['scene'] as Map?)?['setting'] as String?;
      final names = <String>{
        if (setting != null && setting.isNotEmpty) setting,
        for (final key in ['objects', 'regions'])
          for (final o in (j[key] as List?) ?? const [])
            if (o is Map && o['name'] is String) o['name'] as String,
      };
      final caption = parts.length > 1 ? parts[1].trim() : (setting ?? '');
      return MediaCaption(caption, names.toList());
    } catch (_) {
      return null;
    }
  }
}

/// Drops Qwen3's leading `<think>…</think>` block from a token stream, even
/// when the tags are split across pieces.
class ThinkFilter {
  static const _open = '<think>', _close = '</think>';
  final _head = StringBuffer();
  bool _decided = false, _inThink = false;

  String add(String piece) {
    if (_decided && !_inThink) return piece;
    _head.write(piece);
    final text = _head.toString();
    if (!_decided) {
      final trimmed = text.trimLeft();
      if (trimmed.length < _open.length && _open.startsWith(trimmed)) {
        return '';
      }
      _decided = true;
      if (!trimmed.startsWith(_open)) {
        _head.clear();
        return text;
      }
      _inThink = true;
    }
    final end = text.indexOf(_close);
    if (end < 0) return '';
    _inThink = false;
    _head.clear();
    return text.substring(end + _close.length).trimLeft();
  }

  /// What's left when the stream ends (text that only looked like a tag).
  String close() {
    final rest = !_decided ? _head.toString() : '';
    _head.clear();
    return rest;
  }
}

/// Words from live speech: see [AiService.streamTranscribe].
typedef HeardWords = ({String settled, String pending});

/// The app's door to AI: the models on this phone or, when the phone can't
/// run them and the writer agreed, the ones on their server. Loads them when first needed,
/// unloads the chat model 2 minutes after its last use (and when the app
/// goes to the background) and the embedding model after 1 minute.
class AiService extends GetxService with WidgetsBindingObserver {
  AiService({
    AiBackend? backend,
    bool Function()? enabled,
    Future<String?> Function(String modelId)? modelPath,
    ServerAi? server,
    this.chatIdle = const Duration(minutes: 2),
    this.smallIdle = const Duration(minutes: 1),
  }) : _backend = backend ?? IsolateAiBackend(),
       _enabled = enabled ?? (() => AiSettings.enabled),
       _modelPath = modelPath ?? _downloadedPath,
       _serverOverride = server;

  static AiService? _instance;
  static AiService get instance => _instance ??= AiService();
  static set instance(AiService service) => _instance = service;

  static Future<String?> _downloadedPath(String id) async {
    final downloader = ModelDownloader();
    final model = aiModel(id);
    if (!await downloader.isReady(model)) return null;
    return (await downloader.file(model)).path;
  }

  final AiBackend _backend;
  final bool Function() _enabled;
  final Future<String?> Function(String) _modelPath;
  final ServerAi? _serverOverride;
  final Duration chatIdle, smallIdle;

  ServerAi get _server => _serverOverride ?? ServerAi.instance;

  /// Whether Nib's chat goes to the writer's server: never when the model
  /// is on this phone.
  Future<bool> chatsOnServer() async =>
      !_chatLoaded &&
      _server.allowed(ServerAiUse.nib) &&
      await _modelPath('chat') == null;

  /// Whether [embed] goes to the writer's server.
  Future<bool> embedsOnServer() async =>
      !_embedLoaded &&
      _server.allowed(ServerAiUse.search) &&
      await _modelPath('embed') == null;

  final chatState = AiState.off.obs;

  bool _chatLoaded = false, _embedLoaded = false, _chatting = false;
  String? _cactusModel;
  Timer? _chatTimer, _embedTimer;
  Future<void> _cactusTail = Future.value();
  Completer<void>? _listening;
  int _generation = 0;

  bool get enabled => _enabled();

  /// Nib's reply to [messages], piece by piece. Only with [allowServer]
  /// may they go to the writer's server: the writer agreed to that for the
  /// chat with Nib, not for anything else the model does.
  Stream<String> chat(
    List<ChatMessage> messages, {
    int maxTokens = 256,
    bool allowServer = false,
  }) async* {
    if (!_enabled()) throw AiOff();
    final generation = _generation;
    _chatTimer?.cancel();
    if (!_chatLoaded) {
      final path = await _modelPath('chat');
      if (path == null) {
        if (allowServer && _server.allowed(ServerAiUse.nib)) {
          yield* _pieces(_server.chat(messages, maxTokens), generation);
          return;
        }
        chatState.value = AiState.notDownloaded;
        throw AiNotReady('chat');
      }
      chatState.value = AiState.loading;
      try {
        await _backend.loadChat(path);
      } catch (e) {
        chatState.value = AiState.error;
        await _backend.unloadChat();
        rethrow;
      }
      _chatLoaded = true;
      _observeLifecycle();
    }
    yield* _pieces(_backend.chat(messages, maxTokens), generation);
  }

  Stream<String> _pieces(Stream<String> raw, int generation) async* {
    chatState.value = AiState.busy;
    _chatting = true;
    final filter = ThinkFilter();
    try {
      await for (final piece in raw) {
        if (generation != _generation) break;
        final text = filter.add(piece);
        if (text.isNotEmpty) yield text;
      }
      final rest = filter.close();
      if (rest.isNotEmpty && generation == _generation) yield rest;
    } finally {
      _chatting = false;
      if (generation == _generation) {
        if (chatState.value == AiState.busy) chatState.value = AiState.ready;
        if (_chatLoaded) _chatTimer = Timer(chatIdle, unloadChat);
      }
    }
  }

  /// Loads the chat model and has it read [start], the messages every chat
  /// begins with, so the first reply comes sooner. Quiet when it can't:
  /// [chat] reports that.
  Future<void> warmChat(
    List<ChatMessage> start, {
    bool allowServer = false,
  }) async {
    try {
      await chat(start, maxTokens: 0, allowServer: allowServer).drain<void>();
    } catch (_) {}
  }

  bool get chatting => _chatting;

  /// Chatting or listening: background work (the AI index) waits.
  bool get busy => _chatting || _listening != null;

  Future<void> stopChat() async {
    _server.stop();
    _backend.stopChat();
  }

  Future<void> unloadChat() async {
    _chatTimer?.cancel();
    if (_chatting) _backend.stopChat();
    if (!_chatLoaded) return;
    _chatLoaded = false;
    await _backend.unloadChat();
  }

  /// The app went to the background.
  Future<void> onPaused() => unloadChat();

  bool _observing = false;
  void _observeLifecycle() {
    if (_observing) return;
    try {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    } catch (_) {
      // No binding (plain unit tests).
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) unawaited(onPaused());
  }

  /// [text]'s embedding vector, or null when AI is off, there's no model
  /// or it fails. A [private] text (from a vault entry) never goes to the
  /// writer's server.
  Future<Float32List?> embed(String text, {bool private = false}) async {
    if (!_enabled()) return null;
    _embedTimer?.cancel();
    try {
      if (!_embedLoaded) {
        final path = await _modelPath('embed');
        if (path == null) {
          if (private || !_server.allowed(ServerAiUse.search)) return null;
          return await _server.embed(text);
        }
        await _backend.loadEmbed(path);
        _embedLoaded = true;
      }
      return await _backend.embed(text);
    } catch (e) {
      debugPrint('embed failed: $e');
      return null;
    } finally {
      _embedTimer = Timer(smallIdle, _unloadEmbed);
    }
  }

  Future<void> _unloadEmbed() async {
    if (!_embedLoaded) return;
    _embedLoaded = false;
    await _backend.unloadEmbed();
  }

  /// Runs [action] with [modelId] in the Cactus slot, one at a time.
  Future<T?> _withCactus<T>(String modelId, Future<T> Function() action) {
    final result = Completer<T?>();
    _cactusTail = _cactusTail.then((_) async {
      try {
        if (!_enabled()) return result.complete(null);
        if (_cactusModel != modelId) {
          final path = await _modelPath(modelId);
          if (path == null) return result.complete(null);
          await _backend.loadCactus(path);
          _cactusModel = modelId;
        }
        result.complete(await action());
      } catch (e) {
        debugPrint('$modelId failed: $e');
        if (!result.isCompleted) result.complete(null);
      }
    });
    return result.future;
  }

  /// One answer from the live stream: the words that became certain since the
  /// last one (each is given only once) and the ones that may still change.
  static HeardWords? _heardWords(String raw) {
    try {
      final m = jsonDecode(raw) as Map;
      return (
        settled: (m['text'] as String? ?? '').trim(),
        pending: (m['pending'] as String? ?? '').trim(),
      );
    } catch (_) {
      return null;
    }
  }

  static String? _text(String? raw) {
    if (raw == null) return null;
    try {
      return ((jsonDecode(raw) as Map)['text'] as String?)?.trim();
    } catch (_) {
      return raw.trim();
    }
  }

  /// Whistle's transcript of a whole clip (16 kHz mono floats).
  Future<String?> transcribe(Float32List pcm, String lang) async =>
      _text(await _withCactus('whistle', () => _backend.transcribe(pcm, lang)));

  /// Feeds live audio to Whistle; returns the newly heard words. Holds the
  /// Cactus slot until [streamStop], so Mirage can't swap Whistle out
  /// mid-phrase.
  Future<HeardWords?> streamTranscribe(Float32List pcm, String lang) async {
    if (_listening == null) {
      final hold = _listening = Completer<void>();
      final started = Completer<void>();
      unawaited(
        _withCactus('whistle', () async {
          started.complete();
          await hold.future;
        }),
      );
      await started.future.timeout(
        const Duration(seconds: 30),
        onTimeout: () {},
      );
    }
    try {
      return _heardWords(await _backend.streamTranscribe(pcm, lang));
    } catch (e) {
      debugPrint('streamTranscribe failed: $e');
      return null;
    }
  }

  /// The words that were still pending; lets go of the Cactus slot.
  Future<String?> streamStop() async {
    try {
      return _text(await _backend.streamStop());
    } catch (e) {
      debugPrint('streamStop failed: $e');
      return null;
    } finally {
      _listening?.complete();
      _listening = null;
    }
  }

  /// What Mirage sees in an RGB image (3 bytes per pixel).
  Future<MediaCaption?> describe(Uint8List rgb, int w, int h) async {
    final raw = await _withCactus('mirage', () => _backend.describe(rgb, w, h));
    return raw == null ? null : MediaCaption.fromJson(raw);
  }

  /// Stops and frees everything: AI switched off, or the writer signed out.
  Future<void> shutDown() async {
    _generation++;
    _chatTimer?.cancel();
    _embedTimer?.cancel();
    _server.stop();
    _backend.stopChat();
    _listening?.complete();
    _listening = null;
    _chatLoaded = _embedLoaded = false;
    _cactusModel = null;
    await _backend.dispose();
    chatState.value = AiState.off;
  }
}
