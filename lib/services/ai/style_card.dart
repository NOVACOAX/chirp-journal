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
