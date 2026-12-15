import 'dart:async';
import 'dart:typed_data';

import 'package:chirp_journal/services/ai/ai_backend.dart';

/// In-process stand-in for the worker isolate.
class FakeAiBackend implements AiBackend {
  final loaded = <String>{};
  String? cactus;
  bool failChatLoad = false;
  List<String> tokens = ['<think>\n\n</think>\n\n', 'Hi', ' there', '.'];
  Completer<void>? transcribeGate;
  final calls = <String>[];
  List<ChatMessage>? lastMessages;
  final allMessages = <List<ChatMessage>>[];
  StreamController<String>? _chat;

  @override
  Future<void> loadChat(String path) async {
    calls.add('loadChat');
    if (failChatLoad) throw AiBackendError('out of memory');
    loaded.add('chat');
  }

  @override
  Stream<String> chat(List<ChatMessage> messages, int maxTokens) {
    calls.add('chat');
    lastMessages = messages;
    allMessages.add(messages);
    _chat = StreamController<String>();
    () async {
      for (final t in tokens) {
        await Future<void>.delayed(Duration.zero);
        if (_chat!.isClosed) return;
        _chat!.add(t);
      }
      await _chat!.close();
    }();
    return _chat!.stream;
  }

  @override
  void stopChat() => _chat?.close();

  @override
  Future<void> unloadChat() async {
    calls.add('unloadChat');
    loaded.remove('chat');
  }

  @override
  Future<void> loadEmbed(String path) async => loaded.add('embed');

  /// Texts embedded, in order.
  final embedded = <String>[];

  /// The vector for a text; [1, 0] when unset.
  Float32List Function(String text)? vectors;

  @override
  Future<Float32List> embed(String text) async {
    embedded.add(text);
    return vectors?.call(text) ?? Float32List.fromList([1, 0]);
  }

  @override
  Future<void> unloadEmbed() async => loaded.remove('embed');

  @override
  Future<void> loadCactus(String path) async {
    calls.add('loadCactus:${path.split('/').last}');
    cactus = path;
  }

  @override
  Future<String> transcribe(Float32List pcm, String lang) async {
    calls.add('transcribe:start');
    await transcribeGate?.future;
    calls.add('transcribe:end');
    return '{"text":"hello there","language":"en"}';
  }

  /// Replies to successive streamTranscribe calls; the last one repeats.
  List<String> partials = ['{"text":"hello"}'];
  String finalText = '{"text":"hello there"}';
  var _partial = 0;

  /// Samples in each [streamTranscribe] call.
  final streamed = <int>[];

  @override
  Future<String> streamTranscribe(Float32List pcm, String lang) async {
    streamed.add(pcm.length);
    return partials[_partial < partials.length
        ? _partial++
        : partials.length - 1];
  }

  @override
  Future<String> streamStop() async {
    _partial = 0;
    return finalText;
  }

  @override
  Future<String> describe(Uint8List rgb, int w, int h) async {
    calls.add('describe');
    return '{"scene":{"setting":"beach"},"objects":[{"name":"sea"},'
        '{"name":"sand"}],"reasoning":"lang: en | people on a sunny beach | x"}';
  }

  @override
  Future<void> dispose() async {
    calls.add('dispose');
    loaded.clear();
  }
}
