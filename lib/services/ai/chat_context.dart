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

/// A rough token count (about 3.5 characters per token).
int roughTokens(String text) => (text.length / 3.5).ceil();

/// The messages for one reply: [system] with the numbered [excerpts]
/// appended, then as many of the newest [turns] as fit in [budgetTokens].
/// The last turn always stays.
List<ChatMessage> buildContext({
  required String system,
  required List<Excerpt> excerpts,
  required List<ChatMessage> turns,
  int budgetTokens = 3800,
  int Function(String) countTokens = roughTokens,
}) {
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
  var left = budgetTokens - countTokens(head.content);
  final kept = <ChatMessage>[];
  for (var i = turns.length - 1; i >= 0; i--) {
    final cost = countTokens(turns[i].content);
    if (kept.isNotEmpty && cost > left) break;
    kept.insert(0, turns[i]);
    left -= cost;
  }
  return [head, ...kept];
}
