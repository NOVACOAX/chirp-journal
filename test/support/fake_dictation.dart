import 'dart:async';

import 'package:chirp_journal/services/dictation.dart';

/// A [Dictation] that tests drive by hand.
class FakeDictation implements Dictation {
  DictationUnavailable? unavailable;
  bool downloadable = false;
  final started = <String>[];

  /// Said during [stop], like Whistle's last words; null for a phone's
  /// recognizer, which drops them.
  String? lastWords;

  @override
  bool get finishesPhrase => lastWords != null;
  int stops = 0;
  final downloads = <String>[];
  final _partial = StreamController<String>.broadcast();
  final _finals = StreamController<String>.broadcast();
  final _ended = StreamController<void>.broadcast();

  void hear(String text) => _partial.add(text);
  void say(String text) => _finals.add(text);
  void end() => _ended.add(null);

  @override
  Future<DictationUnavailable?> check(String locale) async => unavailable;

  @override
  Future<List<String>> locales() async => ['en-GB', 'fr-FR'];

  @override
  Future<void> start(String locale) async => started.add(locale);

  @override
  Future<void> stop() async {
    stops++;
    if (lastWords case final words?) {
      _finals.add(words);
      _ended.add(null);
    }
  }

  @override
  Stream<String> get partial => _partial.stream;

  @override
  Stream<String> get finals => _finals.stream;

  @override
  Stream<void> get ended => _ended.stream;

  @override
  Future<bool> canDownloadModel(String locale) async => downloadable;

  @override
  Future<void> downloadModel(String locale) async => downloads.add(locale);
}
