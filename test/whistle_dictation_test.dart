import 'dart:async';
import 'dart:typed_data';

import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/dictation.dart';
import 'package:chirp_journal/services/whistle_dictation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_ai_backend.dart';
import 'support/fake_dictation.dart';

class _FakePcm implements PcmSource {
  final _frames = StreamController<Float32List>.broadcast();
  bool running = false;

  @override
  Stream<Float32List> get frames => _frames.stream;

  @override
  Future<void> start() async => running = true;

  @override
  Future<void> stop() async => running = false;

  void frame() => _frames.add(Float32List(1600));
}

void main() {
  final phone = FakeDictation();
  late WhistleDictation whistle;

  setUp(() {
    AiSettings.useMemoryStore();
    AiSettings.enabled = true;
    whistle = WhistleDictation(pcm: _FakePcm(), ready: () async => true);
  });

  test('automatic uses the phone when it can hear offline', () {
    final d = pickDictation(
      engine: DictationEngine.automatic,
      whistleReady: true,
      phoneCheck: null,
      lang: 'en',
      phone: phone,
      whistle: whistle,
    );
    expect(d, same(phone));
  });

  test('automatic uses Whistle on old Android when Whistle is ready', () {
    final d = pickDictation(
      engine: DictationEngine.automatic,
      whistleReady: true,
      phoneCheck: DictationUnavailable.oldAndroid,
      lang: 'de',
      phone: phone,
      whistle: whistle,
    );
    expect(d, same(whistle));
    final notReady = pickDictation(
      engine: DictationEngine.automatic,
      whistleReady: false,
      phoneCheck: DictationUnavailable.oldAndroid,
      lang: 'de',
      phone: phone,
      whistle: whistle,
    );
    expect(notReady, same(phone));
  });

  test('whistle check refuses Japanese', () async {
    expect(await whistle.check('ja-JP'), DictationUnavailable.notSupported);
    expect(await whistle.check('en-GB'), isNull);
    final off = WhistleDictation(pcm: _FakePcm(), ready: () async => false);
    expect(await off.check('en'), DictationUnavailable.notSupported);
    expect(await whistle.canDownloadModel('en'), isFalse);
  });

  test('partials then finals stream from fake PCM', () async {
    final backend = FakeAiBackend()
      ..partials = ['{"text":"I went"}', '{"text":"I went to the"}']
      ..finalText = '{"text":"I went to the beach."}';
    final ai = AiService(backend: backend, modelPath: (id) async => '/m/$id');
    final pcm = _FakePcm();
    final w = WhistleDictation(pcm: pcm, ai: ai, ready: () async => true);
    final partials = <String>[];
    final finals = <String>[];
    var ended = false;
    w.partial.listen(partials.add);
    w.finals.listen(finals.add);
    w.ended.listen((_) => ended = true);

    await w.start('en-GB');
    expect(pcm.running, isTrue);
    pcm.frame();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    pcm.frame();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await w.stop();
    await Future<void>.delayed(Duration.zero);

    expect(partials, ['I went', 'I went to the']);
    expect(finals, ['I went to the beach.']);
    expect(ended, isTrue);
    expect(pcm.running, isFalse);
    expect(backend.cactus, endsWith('whistle'));
  });
}
