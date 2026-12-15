import 'dart:async';
import 'dart:typed_data';

import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_ai_backend.dart';

void main() {
  late FakeAiBackend backend;
  late bool enabled;
  late AiService service;

  setUp(() {
    backend = FakeAiBackend();
    enabled = true;
    service = AiService(
      backend: backend,
      enabled: () => enabled,
      modelPath: (id) async => '/models/$id',
    );
  });

  const hi = [ChatMessage('user', 'hi')];

  test('chat streams tokens in order without the think block', () async {
    final out = await service.chat(hi).toList();
    expect(out.join(), 'Hi there.');
    expect(service.chatState.value, AiState.ready);
  });

  test('load failure becomes AiState.error and frees the slot', () async {
    backend.failChatLoad = true;
    await expectLater(
      service.chat(hi).toList(),
      throwsA(isA<AiBackendError>()),
    );
    expect(service.chatState.value, AiState.error);
    expect(backend.calls, contains('unloadChat'));
    expect(backend.loaded, isNot(contains('chat')));
  });

  test('chat without a downloaded model is notDownloaded', () async {
    service = AiService(
      backend: backend,
      enabled: () => true,
      modelPath: (id) async => null,
    );
    await expectLater(service.chat(hi).toList(), throwsA(isA<AiNotReady>()));
    expect(service.chatState.value, AiState.notDownloaded);
  });

  test('describe waits for an active transcription', () async {
    backend.transcribeGate = Completer<void>();
    final heard = service.transcribe(Float32List(16), 'en');
    await Future<void>.delayed(Duration.zero);
    final seen = service.describe(Uint8List(3), 1, 1);
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(backend.calls, isNot(contains('describe')));
    backend.transcribeGate!.complete();
    expect(await heard, 'hello there');
    final caption = await seen;
    expect(caption!.caption, 'people on a sunny beach');
    expect(caption.objects, containsAll(['beach', 'sea', 'sand']));
    expect(
      backend.calls.indexOf('describe'),
      greaterThan(backend.calls.indexOf('transcribe:end')),
    );
    expect(backend.calls, contains('loadCactus:mirage'));
  });

  test('unloads chat after 2 minutes idle', () {
    fakeAsync((clock) {
      service.chat(hi).toList();
      clock.flushMicrotasks();
      clock.elapse(const Duration(seconds: 1));
      expect(backend.loaded, contains('chat'));
      clock.elapse(const Duration(minutes: 1, seconds: 58));
      expect(backend.loaded, contains('chat'));
      clock.elapse(const Duration(seconds: 2));
      expect(backend.loaded, isNot(contains('chat')));
    });
  });

  test('paused app unloads chat at once', () async {
    await service.chat(hi).toList();
    await service.onPaused();
    expect(backend.loaded, isNot(contains('chat')));
  });

  test('shutDown during a chat ends the stream and unloads', () async {
    backend.tokens = List.filled(20000, 'x');
    final got = <String>[];
    final done = service.chat(hi).listen(got.add).asFuture<void>();
    await Future<void>.delayed(const Duration(milliseconds: 1));
    await service.shutDown();
    await done.timeout(const Duration(seconds: 1));
    expect(got.length, lessThan(20000));
    expect(backend.loaded, isEmpty);
    expect(service.chatState.value, AiState.off);
  });

  test('nothing loads while AI is off', () async {
    enabled = false;
    await expectLater(service.chat(hi).toList(), throwsA(isA<AiOff>()));
    expect(await service.embed('x'), isNull);
    expect(backend.loaded, isEmpty);
  });

  test('embed loads the model once and returns the vector', () async {
    expect(await service.embed('a'), [1, 0]);
    expect(await service.embed('b'), [1, 0]);
    expect(backend.loaded, contains('embed'));
  });

  group('ThinkFilter', () {
    String run(List<String> parts) {
      final f = ThinkFilter();
      return parts.map(f.add).join() + f.close();
    }

    test('drops a leading think block split across pieces', () {
      expect(
        run(['<th', 'ink>\n', 'x', '</thi', 'nk>\n\nHi', ' you']),
        'Hi you',
      );
    });

    test('passes text without a think block', () {
      expect(run(['Hel', 'lo']), 'Hello');
    });

    test('a lone < at the start is kept', () {
      expect(run(['<', '3 you']), '<3 you');
    });
  });
}
