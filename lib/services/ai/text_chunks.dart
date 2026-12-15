import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/services/search_index.dart';

/// [text] in windows of [words] words, each starting [words] − [overlap]
/// words after the last. The last window ends at the last word.
List<String> chunkText(String text, {int words = 200, int overlap = 30}) {
  final all = text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (all.isEmpty) return const [];
  final step = words - overlap;
  final chunks = <String>[];
  for (var start = 0; ; start += step) {
    final end = start + words < all.length ? start + words : all.length;
    chunks.add(all.sublist(start, end).join(' '));
    if (end == all.length) break;
  }
  return chunks;
}

/// What the AI index reads of an entry: its text, mood, feelings, labels,
/// people and place.
String entryIndexText(SearchSource s, {String? placeName}) {
  final mood = moodScore(s.mood)?.word;
  final feelingLabels = [
    for (final id in s.feelings)
      if (id.isNotEmpty) id[0].toUpperCase() + id.substring(1),
  ];
  final place = placeName ?? s.address;
  return [
    plainTextFromDelta(s.json).trim(),
    if (mood != null) 'Mood: $mood',
    if (feelingLabels.isNotEmpty) 'Feelings: ${feelingLabels.join(', ')}',
    if (s.labels.isNotEmpty) 'Labels: ${s.labels.join(', ')}',
    if (s.people.isNotEmpty) 'People: ${s.people.join(', ')}',
    if (place != null && place.isNotEmpty) 'Place: $place',
  ].where((p) => p.isNotEmpty).join('\n');
}
