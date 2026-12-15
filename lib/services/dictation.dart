import 'dart:async';

import 'package:chirp_journal/services/whistle_dictation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get_storage/get_storage.dart';

/// Which recognizer the mic uses (Settings › AI). Automatic: the phone's
/// when it can hear the language offline, otherwise Whistle.
enum DictationEngine { automatic, phone, whistle }

/// Why the mic can't listen.
enum DictationUnavailable {
  /// Android before 12 has no recognizer that is sure to stay on the phone.
  oldAndroid,

  /// The phone has no offline model for the language.
  noOfflineModel,

  /// The microphone or speech permission was refused.
  noPermission,

  /// The phone can't recognise speech offline at all.
  notSupported,
}

/// Speech to text that never leaves the phone. The editor only talks to
/// this, so Phase 6 can add a bundled model (Whistle) beside the platform
/// recognizer.
abstract class Dictation {
  /// Null when [locale] can be heard offline now.
  Future<DictationUnavailable?> check(String locale);

  /// The languages the phone can hear offline, as BCP 47 tags.
  Future<List<String>> locales();

  Future<void> start(String locale);
  Future<void> stop();

  /// The words heard so far in the current phrase.
  Stream<String> get partial;

  /// A finished phrase, to be typed in.
  Stream<String> get finals;

  /// The recognizer stopped on its own (silence, an error).
  Stream<void> get ended;

  /// Whether [stop] sends what's left of the phrase to [finals] before
  /// [ended], so the words shown as [partial] needn't be typed in instead.
  bool get finishesPhrase;

  Future<bool> canDownloadModel(String locale);
  Future<void> downloadModel(String locale);
}

/// The phone's own recognizer in on-device mode, over `chirp/dictation`
/// (DictationChannel.kt, DictationChannel.swift).
class PlatformDictation implements Dictation {
  static const _channel = MethodChannel('chirp/dictation');
  static const _events = EventChannel('chirp/dictation/events');

  final _partial = StreamController<String>.broadcast();
  final _finals = StreamController<String>.broadcast();
  final _ended = StreamController<void>.broadcast();
  StreamSubscription<dynamic>? _sub;

  void _listen() {
    _sub ??= _events.receiveBroadcastStream().listen(
      (event) {
        if (event is! Map) return;
        final text = (event['text'] as String?) ?? '';
        switch (event['type']) {
          case 'partial':
            _partial.add(text);
          case 'final':
            if (text.trim().isNotEmpty) _finals.add(text.trim());
          case 'error':
            if (kDebugMode) print('Dictation error: $text');
            _ended.add(null);
          case 'end':
            _ended.add(null);
        }
      },
      onError: (Object e) {
        if (kDebugMode) print('Dictation events failed: $e');
        _ended.add(null);
      },
    );
  }

  @override
  Future<DictationUnavailable?> check(String locale) async {
    try {
      final r = await _channel.invokeMethod<String>('check', {
        'locale': locale,
      });
      return switch (r) {
        null || 'ok' => null,
        'oldAndroid' => DictationUnavailable.oldAndroid,
        'noOfflineModel' => DictationUnavailable.noOfflineModel,
        'noPermission' => DictationUnavailable.noPermission,
        _ => DictationUnavailable.notSupported,
      };
    } on MissingPluginException {
      return DictationUnavailable.notSupported;
    } catch (e) {
      if (kDebugMode) print('Dictation check failed: $e');
      return DictationUnavailable.notSupported;
    }
  }

  @override
  Future<List<String>> locales() async {
    try {
      final r = await _channel.invokeListMethod<String>('locales');
      return r ?? const [];
    } catch (e) {
      if (kDebugMode) print('Dictation locales failed: $e');
      return const [];
    }
  }

  @override
  Future<void> start(String locale) async {
    _listen();
    await _channel.invokeMethod('start', {'locale': locale});
  }

  @override
  bool get finishesPhrase => false;

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod('stop');
    } catch (e) {
      if (kDebugMode) print('Dictation stop failed: $e');
    }
  }

  @override
  Stream<String> get partial => _partial.stream;

  @override
  Stream<String> get finals => _finals.stream;

  @override
  Stream<void> get ended => _ended.stream;

  @override
  Future<bool> canDownloadModel(String locale) async {
    try {
      return await _channel.invokeMethod<bool>('canDownloadModel', {
            'locale': locale,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> downloadModel(String locale) async {
    try {
      await _channel.invokeMethod('downloadModel', {'locale': locale});
    } catch (e) {
      if (kDebugMode) print('Dictation model download failed: $e');
    }
  }
}

/// The app's [Dictation]: the phone's recognizer or Whistle
/// ([AutoDictation]); tests put a fake here.
Dictation dictation = AutoDictation();

/// Settings › Dictation: the language to listen for.
abstract final class DictationSettings {
  static const _key = 'dictationLocale';
  static Map<String, Object?>? _memory;

  @visibleForTesting
  static void useMemoryStore() => _memory = {};

  /// The chosen language tag, or null for the phone's language.
  static String? get locale {
    final v = _memory != null ? _memory![_key] : GetStorage().read(_key);
    return v is String && v.isNotEmpty ? v : null;
  }

  static set locale(String? tag) {
    if (_memory != null) {
      _memory![_key] = tag;
    } else if (tag == null) {
      GetStorage().remove(_key);
    } else {
      GetStorage().write(_key, tag);
    }
  }
}

/// The phone's language as a BCP 47 tag, e.g. en-GB.
String phoneLanguage() => PlatformDispatcher.instance.locale.toLanguageTag();

const _names = {
  'ar': 'Arabic',
  'cs': 'Czech',
  'da': 'Danish',
  'de': 'German',
  'el': 'Greek',
  'en': 'English',
  'es': 'Spanish',
  'fi': 'Finnish',
  'fr': 'French',
  'he': 'Hebrew',
  'hi': 'Hindi',
  'id': 'Indonesian',
  'it': 'Italian',
  'ja': 'Japanese',
  'ko': 'Korean',
  'nb': 'Norwegian',
  'nl': 'Dutch',
  'pl': 'Polish',
  'pt': 'Portuguese',
  'ro': 'Romanian',
  'ru': 'Russian',
  'sv': 'Swedish',
  'sw': 'Swahili',
  'th': 'Thai',
  'tr': 'Turkish',
  'uk': 'Ukrainian',
  'vi': 'Vietnamese',
  'zh': 'Chinese',
};

/// "English (GB)" for en-GB; the tag itself for a language not listed.
String languageLabel(String tag) {
  final parts = tag.split(RegExp('[-_]'));
  final name = _names[parts.first.toLowerCase()];
  if (name == null) return tag;
  return parts.length > 1 ? '$name (${parts.sublist(1).join('-')})' : name;
}
