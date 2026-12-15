import 'dart:async';
import 'dart:typed_data';

import 'package:chirp_journal/services/ai/ai_downloads.dart';
import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/dictation.dart';
import 'package:flutter/services.dart';

/// Languages Whistle hears.
const whistleLanguages = ['en', 'de', 'fr', 'es', 'it', 'nl', 'pl'];

String _langOf(String locale) =>
    locale.split(RegExp('[-_]')).first.toLowerCase();

/// Live microphone audio: 16 kHz mono float frames of about 100 ms.
abstract class PcmSource {
  Future<void> start();
  Future<void> stop();
  Stream<Float32List> get frames;
}

/// The microphone through `chirp/dictation` (`startPcm` / `stopPcm`) and
/// the `chirp/dictation/pcm` event channel.
class ChannelPcmSource implements PcmSource {
  static const _channel = MethodChannel('chirp/dictation');
  static const _events = EventChannel('chirp/dictation/pcm');

  @override
  late final Stream<Float32List> frames = _events
      .receiveBroadcastStream()
      .where((e) => e is Float32List)
      .cast<Float32List>();

  @override
  Future<void> start() => _channel.invokeMethod('startPcm');

  @override
  Future<void> stop() => _channel.invokeMethod('stopPcm');
}

/// How loud a frame must be (RMS, about −50 dBFS) to count as more than the
/// room: well under quiet speech.
const double _voiceFloor = 0.003;

bool _isLoud(Float32List frame) {
  var sum = 0.0;
  for (final v in frame) {
    sum += v * v;
  }
  return frame.isNotEmpty && sum / frame.length > _voiceFloor * _voiceFloor;
}

/// Chirp's own recognizer (Whistle), on the phone through Cactus.
class WhistleDictation implements Dictation {
  WhistleDictation({
    PcmSource? pcm,
    AiService? ai,
    Future<bool> Function()? ready,
  }) : _pcm = pcm ?? ChannelPcmSource(),
       _aiOverride = ai,
       _ready = ready ?? whistleReady;

  final PcmSource _pcm;
  final AiService? _aiOverride;
  final Future<bool> Function() _ready;

  AiService get _ai => _aiOverride ?? AiService.instance;

  final _partial = StreamController<String>.broadcast();
  final _finals = StreamController<String>.broadcast();
  final _ended = StreamController<void>.broadcast();
  StreamSubscription<Float32List>? _sub;
  final _waiting = <Float32List>[];
  Future<void>? _feeding;

  /// Something louder than the room was heard. Until then nothing goes to
  /// Whistle, which makes up words ("Oh.") when all it gets is silence.
  bool _heard = false;

  /// Frames kept from before the first loud one, so a soft start isn't cut.
  static const _leadIn = 5;
  String _lang = 'en';

  /// The words last shown as [partial].
  String _pending = '';

  /// Frames given to Whistle at a time, about a second: with shorter pieces
  /// it mishears more and works the phone much harder.
  static const _chunk = 10;

  @override
  bool get finishesPhrase => true;

  @override
  Future<DictationUnavailable?> check(String locale) async {
    if (!whistleLanguages.contains(_langOf(locale))) {
      return DictationUnavailable.notSupported;
    }
    return await _ready() ? null : DictationUnavailable.notSupported;
  }

  @override
  Future<List<String>> locales() async => whistleLanguages;

  @override
  Future<void> start(String locale) async {
    _lang = _langOf(locale);
    _pending = '';
    _waiting.clear();
    _heard = false;
    _sub = _pcm.frames.listen((frame) {
      _waiting.add(frame);
      if (!_heard) {
        _heard = _isLoud(frame);
        if (!_heard) {
          if (_waiting.length > _leadIn) _waiting.removeAt(0);
          return;
        }
      }
      if (_waiting.length < _chunk) return;
      _feeding ??= _feed(_chunk).whenComplete(() => _feeding = null);
    });
    await _pcm.start();
  }

  /// Sends what has piled up once it's [atLeast] frames, one call at a time,
  /// joining frames that arrived while Whistle was busy. Words that are
  /// certain go to [finals] as they come, the rest to [partial].
  Future<void> _feed(int atLeast) async {
    while (_waiting.length >= atLeast) {
      final frames = List.of(_waiting);
      _waiting.clear();
      final joined = Float32List(frames.fold(0, (a, f) => a + f.length));
      var at = 0;
      for (final f in frames) {
        joined.setAll(at, f);
        at += f.length;
      }
      final words = await _ai.streamTranscribe(joined, _lang);
      if (words == null) continue;
      if (words.settled.isNotEmpty) _finals.add(words.settled);
      if (words.pending != _pending) {
        _pending = words.pending;
        _partial.add(_pending);
      }
    }
  }

  @override
  Future<void> stop() async {
    await _pcm.stop();
    await _sub?.cancel();
    _sub = null;
    await _feeding;
    if (!_heard) {
      _waiting.clear();
      _ended.add(null);
      return;
    }
    await _feed(1);
    final words = await _ai.streamStop();
    // * Null when Whistle failed: keep the words the writer saw.
    final text = words ?? _pending;
    if (text.isNotEmpty) _finals.add(text);
    _pending = '';
    _ended.add(null);
  }

  @override
  Stream<String> get partial => _partial.stream;

  @override
  Stream<String> get finals => _finals.stream;

  @override
  Stream<void> get ended => _ended.stream;

  @override
  Future<bool> canDownloadModel(String locale) async => false;

  @override
  Future<void> downloadModel(String locale) async {}
}

/// Whether AI is on and Whistle is on this phone.
Future<bool> whistleReady() async {
  if (!AiSettings.enabled) return false;
  final downloads = AiDownloads.instance;
  return downloads.downloader.isReady(aiModel('whistle'));
}

/// Which recognizer to use for [lang]. Whistle only when it's ready and
/// hears the language; Automatic prefers the phone when it can hear
/// offline.
Dictation pickDictation({
  required DictationEngine engine,
  required bool whistleReady,
  required DictationUnavailable? phoneCheck,
  required String lang,
  required Dictation phone,
  required Dictation whistle,
}) {
  final whistleOk = whistleReady && whistleLanguages.contains(_langOf(lang));
  return switch (engine) {
    DictationEngine.phone => phone,
    DictationEngine.whistle => whistleOk ? whistle : phone,
    DictationEngine.automatic =>
      phoneCheck == null || !whistleOk ? phone : whistle,
  };
}

/// The app's mic: picks the phone's recognizer or Whistle each time it
/// checks a language (Settings › AI › Dictation).
class AutoDictation implements Dictation {
  AutoDictation({Dictation? phone, Dictation? whistle})
    : phone = phone ?? PlatformDictation(),
      whistle = whistle ?? WhistleDictation() {
    for (final d in [this.phone, this.whistle]) {
      d.partial.listen(_partial.add);
      d.finals.listen(_finals.add);
      d.ended.listen(_ended.add);
    }
  }

  final Dictation phone;
  final Dictation whistle;
  late Dictation _current = phone;

  final _partial = StreamController<String>.broadcast();
  final _finals = StreamController<String>.broadcast();
  final _ended = StreamController<void>.broadcast();

  Future<Dictation> _pick(String locale) async {
    final engine = AiSettings.dictationEngine;
    final ready = await whistleReady();
    final phoneCheck = engine == DictationEngine.automatic && ready
        ? await phone.check(locale)
        : null;
    return pickDictation(
      engine: engine,
      whistleReady: ready,
      phoneCheck: phoneCheck,
      lang: locale,
      phone: phone,
      whistle: whistle,
    );
  }

  @override
  Future<DictationUnavailable?> check(String locale) async {
    _current = await _pick(locale);
    return _current.check(locale);
  }

  @override
  Future<List<String>> locales() async {
    if (!await whistleReady() ||
        AiSettings.dictationEngine == DictationEngine.phone) {
      return phone.locales();
    }
    final all = {...await phone.locales(), ...whistleLanguages};
    return all.toList();
  }

  @override
  bool get finishesPhrase => _current.finishesPhrase;

  @override
  Future<void> start(String locale) => _current.start(locale);

  @override
  Future<void> stop() => _current.stop();

  @override
  Stream<String> get partial => _partial.stream;

  @override
  Stream<String> get finals => _finals.stream;

  @override
  Stream<void> get ended => _ended.stream;

  @override
  Future<bool> canDownloadModel(String locale) =>
      _current == phone ? phone.canDownloadModel(locale) : Future.value(false);

  @override
  Future<void> downloadModel(String locale) => phone.downloadModel(locale);
}
