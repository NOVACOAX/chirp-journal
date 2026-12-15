import 'dart:math';
import 'dart:typed_data';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/ai/ai_index.dart';
import 'package:chirp_journal/services/ai/ai_indexer.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/chat_context.dart';
import 'package:chirp_journal/services/ai/text_chunks.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:chirp_journal/shared/variables.dart';

/// Extra excerpts for a message, e.g. the pages of people it names.
typedef ExtraExcerpts = Future<List<Excerpt>> Function(String message);

/// Extra excerpts every recall adds; personas plug in here.
ExtraExcerpts? recallExtras;

double _dot(Float32List a, Float32List b) {
  var dot = 0.0, na = 0.0, nb = 0.0;
  for (var i = 0; i < min(a.length, b.length); i++) {
    dot += a[i] * b[i];
    na += a[i] * a[i];
    nb += b[i] * b[i];
  }
  return na == 0 || nb == 0 ? 0 : dot / sqrt(na * nb);
}

/// Up to [max] past entries that may help Nib answer [message], each as
/// the part (≤ 120 words) that matched best. Only entries in [visibleIds]
/// (the journal as shown, so vault entries only while unlocked). Nothing
/// when "Nib can read my journal" is off. Without [includeVault] vault
/// entries stay out even while the vault is open.
Future<List<Excerpt>> recall(
  String message, {
  int max = 3,
  double minScore = 0.8,
  AiService? ai,
  AiIndex? index,
  JournalModel? Function(String id)? lookup,
  Set<String>? visibleIds,
  bool includeVault = true,
}) async {
  if (!AiSettings.nibReadsJournal) return const [];
  ai ??= AiService.instance;
  index ??= AiIndex.instance;
  if (!ai.enabled || !index.isOpen) return const [];
  final qv = await ai.embed('query: $message');
  if (qv == null) return const [];
  final visible = visibleIds ?? {for (final e in journalEntriesList) ?e.id};
  final scored = <({String id, int chunk, double score})>[];
  for (final e in index.entries) {
    if (!visible.contains(e.entryId)) continue;
    var best = -1.0, at = 0;
    for (var i = 0; i < e.chunks.length; i++) {
      final s = _dot(qv, e.chunks[i]);
      if (s > best) {
        best = s;
        at = i;
      }
    }
    if (best >= minScore) scored.add((id: e.entryId, chunk: at, score: best));
  }
  scored.sort((a, b) => b.score.compareTo(a.score));
  final find = lookup ?? findEntry;
  final out = <Excerpt>[];
  for (final s in scored) {
    if (out.length >= max) break;
    final entry = find(s.id);
    final date = entry?.timestamp;
    if (entry == null || date == null) continue;
    if (entry.isPrivate && !includeVault) continue;
    final chunks = chunkText(indexTextOf(entry, index));
    if (chunks.isEmpty) continue;
    final words = chunks[s.chunk.clamp(0, chunks.length - 1)].split(' ');
    out.add(
      Excerpt(
        entryId: s.id,
        date: date,
        text: words.length > 120
            ? '${words.take(120).join(' ')}…'
            : words.join(' '),
        inVault: entry.inVault,
      ),
    );
  }
  final extras = recallExtras;
  if (extras != null) out.addAll(await extras(message));
  return out;
}
