import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:chirp_journal/services/ai/ai_native.dart';

/// One message of a chat, as the chat template wants it.
class ChatMessage {
  const ChatMessage(this.role, this.content);

  /// `system`, `user` or `assistant`.
  final String role;
  final String content;

  Map<String, String> toJson() => {'role': role, 'content': content};

  @override
  bool operator ==(Object other) =>
      other is ChatMessage && other.role == role && other.content == content;

  @override
  int get hashCode => Object.hash(role, content);

  @override
  String toString() => '$role: $content';
}

class AiBackendError implements Exception {
  AiBackendError(this.message);
  final String message;
  @override
  String toString() => 'AiBackendError: $message';
}

/// What [AiService] needs from the models. The real one runs them on a
/// worker isolate ([IsolateAiBackend]); tests use an in-process fake.
abstract class AiBackend {
  Future<void> loadChat(String path);
  Stream<String> chat(List<ChatMessage> messages, int maxTokens);

  /// Ends the running [chat] after its current token. Any thread.
  void stopChat();
  Future<void> unloadChat();

  Future<void> loadEmbed(String path);
  Future<Float32List> embed(String text);
  Future<void> unloadEmbed();

  /// Loads Whistle or Mirage into the Cactus engine's single slot.
  Future<void> loadCactus(String path);
  Future<String> transcribe(Float32List pcm, String lang);
  Future<String> streamTranscribe(Float32List pcm, String lang);
  Future<String> streamStop();
  Future<String> describe(Uint8List rgb, int w, int h);

  /// Frees everything. The backend may be used again afterwards.
  Future<void> dispose();
}

/// Runs [AiNative] on one long-lived worker isolate, which owns every
/// native handle. Calls are answered in order.
class IsolateAiBackend implements AiBackend {
  Isolate? _isolate;
  SendPort? _send;
  ReceivePort? _receive;
  Future<void>? _starting;
  int _nextId = 0;
  final _pending = <int, Completer<Object?>>{};
  final _streams = <int, StreamController<String>>{};
  AiNative? _stopper;

  Future<void> _start() => _starting ??= () async {
    final receive = _receive = ReceivePort();
    final ready = Completer<SendPort>();
    receive.listen((message) {
      if (message is SendPort) {
        ready.complete(message);
        return;
      }
      final list = message as List;
      final id = list[0] as int;
      switch (list[1]) {
        case 'ok':
          _pending.remove(id)?.complete(list[2]);
        case 'err':
          final error = AiBackendError(list[2] as String);
          _pending.remove(id)?.completeError(error);
          _streams.remove(id)
            ?..addError(error)
            ..close();
        case 'tok':
          _streams[id]?.add(list[2] as String);
        case 'end':
          _streams.remove(id)?.close();
      }
    });
    _isolate = await Isolate.spawn(_workerMain, receive.sendPort);
    _send = await ready.future;
  }();

  Future<T> _call<T>(String op, [List<Object?> args = const []]) async {
    await _start();
    final id = _nextId++;
    final done = _pending[id] = Completer<Object?>();
    _send!.send([id, op, ...args]);
    return await done.future as T;
  }

  @override
  Future<void> loadChat(String path) => _call('loadChat', [path]);

  @override
  Stream<String> chat(List<ChatMessage> messages, int maxTokens) {
    final id = _nextId++;
    final controller = _streams[id] = StreamController<String>();
    _start().then((_) {
      _send!.send([
        id,
        'chat',
        [for (final m in messages) m.toJson()],
        maxTokens,
      ]);
    });
    return controller.stream;
  }

  @override
  void stopChat() {
    // The worker is busy inside the native call: stop it from here. The
    // flag is process-wide.
    if (_send == null) return;
    (_stopper ??= AiNative()).llmStop(0);
  }

  @override
  Future<void> unloadChat() => _call('unloadChat');

  @override
  Future<void> loadEmbed(String path) => _call('loadEmbed', [path]);

  @override
  Future<Float32List> embed(String text) => _call('embed', [text]);

  @override
  Future<void> unloadEmbed() => _call('unloadEmbed');

  @override
  Future<void> loadCactus(String path) => _call('loadCactus', [path]);

  @override
  Future<String> transcribe(Float32List pcm, String lang) =>
      _call('transcribe', [pcm, lang]);

  @override
  Future<String> streamTranscribe(Float32List pcm, String lang) =>
      _call('streamTranscribe', [pcm, lang]);

  @override
  Future<String> streamStop() => _call('streamStop');

  @override
  Future<String> describe(Uint8List rgb, int w, int h) =>
      _call('describe', [rgb, w, h]);

  @override
  Future<void> dispose() async {
    if (_send != null) {
      stopChat();
      try {
        await _call<void>('dispose').timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
    _isolate?.kill(priority: Isolate.immediate);
    _receive?.close();
    for (final c in _pending.values) {
      c.completeError(AiBackendError('AI stopped'));
    }
    for (final s in _streams.values) {
      s.close();
    }
    _pending.clear();
    _streams.clear();
    _isolate = null;
    _send = null;
    _receive = null;
    _starting = null;
  }
}

void _workerMain(SendPort out) {
  final receive = ReceivePort();
  out.send(receive.sendPort);
  final ai = AiNative();
  var chatLoaded = false, embedLoaded = false;

  receive.listen((message) {
    final m = message as List;
    final id = m[0] as int;
    void ok([Object? value]) => out.send([id, 'ok', value]);
    try {
      switch (m[1] as String) {
        case 'loadChat':
          if (chatLoaded) ai.llmFree(0);
          chatLoaded = false;
          ai.llmLoad(m[2] as String);
          chatLoaded = true;
          ok();
        case 'chat':
          final messages = [
            for (final e in m[2] as List) Map<String, String>.from(e as Map),
          ];
          ai.llmChat(0, messages, m[3] as int, (piece) {
            out.send([id, 'tok', piece]);
          });
          out.send([id, 'end']);
        case 'unloadChat':
          if (chatLoaded) ai.llmFree(0);
          chatLoaded = false;
          ok();
        case 'loadEmbed':
          if (embedLoaded) ai.embedFree(0);
          embedLoaded = false;
          ai.embedLoad(m[2] as String);
          embedLoaded = true;
          ok();
        case 'embed':
          ok(ai.embed(0, m[2] as String));
        case 'unloadEmbed':
          if (embedLoaded) ai.embedFree(0);
          embedLoaded = false;
          ok();
        case 'loadCactus':
          ai.cactusLoad(m[2] as String);
          ok();
        case 'transcribe':
          ok(ai.transcribe(m[2] as Float32List, m[3] as String));
        case 'streamTranscribe':
          ok(ai.streamTranscribe(m[2] as Float32List, m[3] as String));
        case 'streamStop':
          ok(ai.streamStop());
        case 'describe':
          ok(ai.describe(m[2] as Uint8List, m[3] as int, m[4] as int));
        case 'dispose':
          if (chatLoaded) ai.llmFree(0);
          if (embedLoaded) ai.embedFree(0);
          chatLoaded = embedLoaded = false;
          ok();
      }
    } catch (e) {
      out.send([id, 'err', e is AiNativeError ? e.message : '$e']);
    }
  });
}
