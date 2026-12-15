import 'package:chirp_journal/services/ai/nib_voice.dart';
import 'package:chirp_journal/services/ai/style_card.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:flutter_test/flutter_test.dart';

SearchSource _s(String text) => SearchSource(
  id: text.hashCode.toString(),
  json: '[{"insert":"${text.replaceAll('"', '\\"')}\\n"}]',
  labels: const [],
  address: null,
  timestamp: DateTime(2026, 1, 1),
  hasPhoto: false,
  hasVideo: false,
  hasAudio: false,
  favorite: false,
  pinned: false,
);

void main() {
  test('style card spots emoji and short entries', () {
    final card = styleFrom([
      _s('lol great day 😂'),
      _s('tired. pizza 🍕'),
      _s('ok ok'),
    ]);
    expect(card.usesEmoji, isTrue);
    expect(card.typicalWords, lessThan(10));
    expect(card.casual, isTrue);

    final formal = styleFrom([
      for (var i = 0; i < 3; i++)
        _s(
          'Today I went to the museum with my colleagues. We spent the '
          'afternoon looking at paintings, and afterwards we had dinner. '
          'It was a pleasant and quiet day overall.',
        ),
    ]);
    expect(formal.usesEmoji, isFalse);
    expect(formal.casual, isFalse);
    expect(formal.typicalWords, greaterThan(20));
    expect(styleFrom(const []), same(StyleCard.neutral));
  });

  test('system prompt for a low mood asks for gentler replies but never says '
      'mood', () {
    final short = styleFrom([_s('meh 😂'), _s('ok 🍕')]);
    final p = nibSystemPrompt(style: short, latestMood: 1);
    expect(p, contains('extra gentle'));
    expect(p, contains('very short'));
    expect(p, contains('emoji now and then'));
    expect(p.toLowerCase(), isNot(contains('mood')));
  });
}
