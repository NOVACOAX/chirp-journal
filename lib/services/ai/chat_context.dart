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

/// The messages for one reply: [system] with the numbered [excerpts]
/// appended, then as many of the newest [turns] as fit, leaving room for a
/// reply of [maxTokens] in the [contextTokens] window (or within
/// [budgetTokens] when given). The last turn always stays, cut to fit.
List<ChatMessage> buildContext({
  required String system,
  required List<Excerpt> excerpts,
  required List<ChatMessage> turns,
  int maxTokens = 256,
  int? budgetTokens,
  int Function(String) countTokens = roughTokens,
}) {
  final budget = budgetTokens ?? contextTokens - maxTokens - _templateSpare;
  final overhead = budgetTokens == null ? messageOverheadTokens : 0;
  final buffer = StringBuffer(system);
  if (excerpts.isNotEmpty) {
    buffer.write('\n\nNotes from the writer\'s past entries:');
    for (var i = 0; i < excerpts.length; i++) {
      final e = excerpts[i];
      buffer.write(
        '\n[${i + 1}] ${DateFormat('d MMMM y').format(e.date)}: ${e.text}',
      );
    }
  }
  final head = ChatMessage('system', buffer.toString());
  var left = budget - countTokens(head.content) - overhead;
  final kept = <ChatMessage>[];
  for (var i = turns.length - 1; i >= 0; i--) {
    final t = turns[i];
    final cost = countTokens(t.content) + overhead;
    if (kept.isEmpty && cost > left) {
      // * The newest turn always stays; cut it to what's left.
      final room = left - overhead;
      kept.add(ChatMessage(t.role, fitTokens(t.content, room > 0 ? room : 0)));
      break;
    }
    if (cost > left) break;
    kept.insert(0, t);
    left -= cost;
  }
  return [head, ...kept];
}
