import 'package:chirp_journal/services/ai/ai_backend.dart';
import 'package:intl/intl.dart';

/// A bit of a past entry Nib may bring up.
class Excerpt {
  const Excerpt({
    required this.entryId,
    required this.date,
    required this.text,
    this.inVault = false,
  });
  final String entryId;
  final DateTime date;
  final String text;

  /// From a vault entry: dropped when the vault locks.
  final bool inVault;
}

/// The chat model's context window (`llmLoad`'s `nCtx`).
const int contextTokens = 4096;

/// Tokens the chat template adds around each message, and spare room.
const int messageOverheadTokens = 8;
const int _templateSpare = 64;

/// A rough token count: about 3.5 ASCII characters per token, and a token
/// for each other character (Chinese, Japanese and Korean take about one
/// each; this over-counts accented letters, which is the safe side).
int roughTokens(String text) {
  var ascii = 0, other = 0;
  for (final r in text.runes) {
    if (r < 128) {
      ascii++;
    } else {
      other++;
    }
  }
  return (ascii / 3.5).ceil() + other;
}

/// [text] cut to about [maxTokens] by [roughTokens], at a character.
String fitTokens(String text, int maxTokens) {
  if (roughTokens(text) <= maxTokens) return text;
  final out = StringBuffer();
  var ascii = 0, other = 0;
  for (final r in text.runes) {
    if (r < 128) {
      ascii++;
    } else {
      other++;
    }
    if ((ascii / 3.5).ceil() + other > maxTokens) break;
    out.writeCharCode(r);
  }
  return out.toString();
}

/// The messages for one reply: [system], the [examples], then as many of the
/// newest [turns] as fit, leaving room for a reply of [maxTokens] in the
/// [contextTokens] window (or within [budgetTokens] when given). The last
/// turn always stays, cut to fit. The numbered [excerpts] go right before it
/// rather than in [system]: the model keeps what it has read up to the first
/// change, so the fixed part isn't read again for every message.
List<ChatMessage> buildContext({
  required String system,
  required List<Excerpt> excerpts,
  required List<ChatMessage> turns,
  List<ChatMessage> examples = const [],
  int maxTokens = 256,
  int? budgetTokens,
  int Function(String) countTokens = roughTokens,
}) {
  final budget = budgetTokens ?? contextTokens - maxTokens - _templateSpare;
  final overhead = budgetTokens == null ? messageOverheadTokens : 0;
  int cost(ChatMessage m) => countTokens(m.content) + overhead;
  final head = [ChatMessage('system', system), ...examples];
  final notes = excerpts.isEmpty
      ? null
      : ChatMessage(
          'system',
          [
            'Notes from the writer\'s past entries, for you to know:',
            for (final (i, e) in excerpts.indexed)
              '[${i + 1}] ${DateFormat('d MMMM y').format(e.date)}: ${e.text}',
          ].join('\n'),
        );
  var left = budget - [...head, ?notes].fold<int>(0, (sum, m) => sum + cost(m));
  final kept = <ChatMessage>[];
  for (final t in turns.reversed) {
    if (kept.isEmpty && cost(t) > left) {
      // * The newest turn always stays; cut it to what's left.
      final room = left - overhead;
      kept.add(ChatMessage(t.role, fitTokens(t.content, room > 0 ? room : 0)));
      break;
    }
    if (cost(t) > left) break;
    kept.insert(0, t);
    left -= cost(t);
  }
  if (notes != null) kept.insert(kept.isEmpty ? 0 : kept.length - 1, notes);
  return [...head, ...kept];
}
