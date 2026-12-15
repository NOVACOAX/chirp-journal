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

  /// About 100 ms of sound at [level].
  void frame([double level = 0.1]) =>
      _frames.add(Float32List(1600)..fillRange(0, 1600, level));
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

  /// Feeds a second of sound, enough for one call to Whistle.
  Future<void> second(_FakePcm pcm) async {
    for (var i = 0; i < 10; i++) {
      pcm.frame();
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }

  test('settled words are typed as they come, and none are lost', () async {
    // * What Cactus really answers: `text` is only what's new each time.
    final backend = FakeAiBackend()
      ..partials = [
        '{"text":"Today I","pending":"walked to"}',
        '{"text":"walked to the market","pending":"with mice."}',
        '{"text":"","pending":"with my sister."}',
      ]
      ..finalText = '{"text":"with my sister.","pending":""}';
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
    await second(pcm);
    await second(pcm);
    expect(finals, ['Today I', 'walked to the market']);
    pcm.frame();
    await w.stop();
    await Future<void>.delayed(Duration.zero);

    expect(partials, ['walked to', 'with mice.', 'with my sister.']);
    expect(finals.join(' '), 'Today I walked to the market with my sister.');
    expect(ended, isTrue);
    expect(pcm.running, isFalse);
    expect(backend.cactus, endsWith('whistle'));
    // * A second at a time, and the last bit on stop.
    expect(backend.streamed, [16000, 16000, 1600]);
  });

  test('silence never reaches Whistle, and types nothing', () async {
    final backend = FakeAiBackend()..finalText = '{"text":"Oh."}';
    final ai = AiService(backend: backend, modelPath: (id) async => '/m/$id');
    final pcm = _FakePcm();
    final w = WhistleDictation(pcm: pcm, ai: ai, ready: () async => true);
    final heard = <String>[];
    var ended = false;
    w.partial.listen(heard.add);
    w.finals.listen(heard.add);
    w.ended.listen((_) => ended = true);

    await w.start('en');
    for (var i = 0; i < 20; i++) {
      pcm.frame(0.001);
      await Future<void>.delayed(Duration.zero);
    }
    await w.stop();
    await Future<void>.delayed(Duration.zero);
    expect(heard, isEmpty);
    expect(ended, isTrue);
    expect(backend.cactus, isNull);
  });

  test('the half second before the first word is kept', () async {
    final backend = FakeAiBackend();
    final ai = AiService(backend: backend, modelPath: (id) async => '/m/$id');
    final pcm = _FakePcm();
    final w = WhistleDictation(pcm: pcm, ai: ai, ready: () async => true);
    await w.start('en');
    for (var i = 0; i < 20; i++) {
      pcm.frame(0.001);
    }
    pcm.frame();
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await w.stop();
    expect(backend.streamed, [6 * 1600]);
  });
}
