import 'package:chirp_journal/services/search_index.dart';

/// How the writer writes, so Nib can match it. Never shown or mentioned.
class StyleCard {
  const StyleCard({
    required this.typicalWords,
    required this.usesEmoji,
    required this.lang,
    required this.casual,
  });

  /// Typical words per entry.
  final int typicalWords;
  final bool usesEmoji;

  /// Language code of most entries, e.g. `en`.
  final String lang;

  /// Lowercase starts, slang, few full stops.
  final bool casual;

  static const neutral = StyleCard(
    typicalWords: 120,
    usesEmoji: false,
    lang: 'en',
    casual: false,
  );
}

final _emoji = RegExp(r'\p{Extended_Pictographic}', unicode: true);
final _slang = RegExp(
  r'\b(lol|lmao|haha+|omg|idk|tbh|ngl|gonna|wanna|kinda|ya|yeah|nah)\b',
  caseSensitive: false,
);

/// The writer's style from their recent entries (the 30 newest): typical
/// length, emoji, and whether they write casually.
StyleCard styleFrom(Iterable<SearchSource> recent) {
  final sorted = recent.where((s) => s.timestamp != null).toList()
    ..sort((a, b) => b.timestamp!.compareTo(a.timestamp!));
  final texts = [
    for (final s in sorted.take(30))
      if (plainTextFromDelta(s.json).trim() case final t when t.isNotEmpty) t,
  ];
  if (texts.isEmpty) return StyleCard.neutral;
  final words = [for (final t in texts) t.split(RegExp(r'\s+')).length]..sort();
  final emoji = texts.where(_emoji.hasMatch).length;
  final casual = texts.where((t) {
    final first = t.runes.first;
    final ch = String.fromCharCode(first);
    return (ch.toLowerCase() == ch && ch.toUpperCase() != ch) ||
        _slang.hasMatch(t);
  }).length;
  return StyleCard(
    typicalWords: words[words.length ~/ 2],
    usesEmoji: emoji * 10 >= texts.length * 3,
    lang: 'en',
    casual: casual * 2 >= texts.length,
  );
}
