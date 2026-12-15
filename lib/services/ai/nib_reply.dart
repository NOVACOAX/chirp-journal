import 'package:chirp_journal/services/ai/nib_voice.dart';

class ParsedReply {
  const ParsedReply(this.reaction, this.text, this.citations);
  final NibReaction? reaction;
  final String text;

  /// 1-based excerpt numbers Nib referred to, in order, without repeats.
  final List<int> citations;
}

final _wordTag = RegExp(r'\[([A-Za-z]+)\]');
final _numberTag = RegExp(r'\s*\[(\d+)\]');
final _leadingTags = RegExp(r'^\s*(\[[A-Za-z]+\]\s*)+');

/// Nib's reply as shown: the leading reaction tag becomes [reaction], `[n]`
/// for 1 ≤ n ≤ [excerptCount] become [citations], and every tag is taken
/// out of the text.
ParsedReply parseReply(String raw, int excerptCount) {
  NibReaction? reaction;
  final lead = _leadingTags.firstMatch(raw);
  if (lead != null) {
    for (final m in _wordTag.allMatches(lead.group(0)!)) {
      final name = m.group(1)!.toLowerCase();
      reaction = NibReaction.values.where((r) => r.name == name).firstOrNull;
      if (reaction != null) break;
    }
  }
  final citations = <int>[];
  var text = raw.replaceAll(_wordTag, '').replaceAllMapped(_numberTag, (m) {
    final n = int.parse(m.group(1)!);
    if (n >= 1 && n <= excerptCount && !citations.contains(n)) {
      citations.add(n);
    }
    return '';
  });
  // * The model sometimes copies the tag's meaning from the prompt
  // * ("[sad] loss or hurt I'm sorry"): drop it.
  if (reaction != null) {
    final guide = RegExp(
      '^\\s*[(]?(?:for )?${RegExp.escape(reaction.guide)}[)]?[\\s:.,;-]*',
      caseSensitive: false,
    );
    text = text.replaceFirst(guide, '');
  }
  text = text
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
      .join('\n')
      .replaceAllMapped(RegExp(r' ([.,!?;:])'), (m) => m.group(1)!)
      .trim();
  return ParsedReply(reaction, text, citations);
}

final _sentence = RegExp(r'[^.!?…\n]+(?:[.!?…]+|\n|$)\s*');
final _firstPerson = RegExp(r"^(i|i'm|i've|i'd|i'll|my)$");

List<String> _words(String text) => [
  for (final m in RegExp(
    r"[\p{L}\p{M}\p{N}']+",
    unicode: true,
  ).allMatches(text.toLowerCase().replaceAll(RegExp('[’‘`]'), "'")))
    m.group(0)!,
];

/// Whether [sentence] says the writer's words ([said]) back: the same words
/// in the same order, or Nib speaking as "I" with mostly the writer's words
/// ("I hate myself too"). Under three words doesn't count ("What's up?").
bool _parrots(List<String> sentence, List<String> said) {
  if (sentence.length < 3) return false;
  if (' ${said.join(' ')} '.contains(' ${sentence.join(' ')} ')) return true;
  if (!_firstPerson.hasMatch(sentence.first)) return false;
  // * "I'm sorry you miss your dad" is about the writer.
  if (sentence.any((w) => w.startsWith('you'))) return false;
  final shared = sentence.where(said.contains).length;
  return shared * 10 >= sentence.length * 7;
}

/// [reply] without the sentences that only say the writer's message [said]
/// back as Nib's own feelings. While the reply still streams ([done] is
/// false), a last sentence that has so far used only the writer's words is
/// held back, so a parroted one never shows.
String withoutParroting(String reply, String said, {bool done = true}) {
  final saidWords = _words(said);
  final out = StringBuffer();
  for (final m in _sentence.allMatches(reply)) {
    final sentence = m.group(0)!;
    final words = _words(sentence);
    final open = !done && m.end == reply.length;
    if (open && !RegExp(r'[.!?…\n]\s*$').hasMatch(sentence)) {
      // * The last word may be cut short ("hate my" of "hate myself").
      final sure = words.isEmpty ? words : words.sublist(0, words.length - 1);
      if (sure.every(saidWords.contains) &&
          (words.isEmpty || saidWords.any((w) => w.startsWith(words.last)))) {
        break;
      }
      if (_firstPerson.hasMatch(words.first) &&
          !words.any((w) => w.startsWith('you')) &&
          sure.where(saidWords.contains).length * 10 >= sure.length * 7) {
        break;
      }
    }
    if (_parrots(words, saidWords)) continue;
    out.write(sentence);
  }
  return out.toString().trim();
}
