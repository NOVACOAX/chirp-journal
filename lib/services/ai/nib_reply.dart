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
  text = text
      .split('\n')
      .map((line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
      .join('\n')
      .replaceAllMapped(RegExp(r' ([.,!?;:])'), (m) => m.group(1)!)
      .trim();
  return ParsedReply(reaction, text, citations);
}
