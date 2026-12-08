import 'package:chirp_journal/services/mood_stats.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/widgets/mood/mood_face.dart';
import 'package:flutter/material.dart';

/// "Brighter days" and "Harder days": labels and places whose entries sit
/// well above or below the usual mood. Draws nothing when both are empty.
class MoodLinks extends StatelessWidget {
  const MoodLinks({super.key, required this.brighter, required this.harder});

  final List<MoodLink> brighter;
  final List<MoodLink> harder;

  bool get isEmpty => brighter.isEmpty && harder.isEmpty;

  @override
  Widget build(BuildContext context) {
    if (isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (brighter.isNotEmpty) _Side(title: 'Brighter days', links: brighter),
        if (brighter.isNotEmpty && harder.isNotEmpty)
          const SizedBox(height: 12),
        if (harder.isNotEmpty) _Side(title: 'Harder days', links: harder),
      ],
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({required this.title, required this.links});

  final String title;
  final List<MoodLink> links;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: theme.textTheme.titleSmall),
        ),
        const SizedBox(height: 4),
        for (final link in links) _Row(link: link),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.link});

  final MoodLink link;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final score = roundedScore(link.average)!;
    final word = moodScore(score)!.word;
    final place = link.kind == MoodLinkKind.place;
    final entries = '${link.count} ${link.count == 1 ? 'entry' : 'entries'}';
    return Semantics(
      label:
          '${place ? 'Place' : 'Label'} ${link.name}: on average $word, $entries',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(
              place ? Icons.place_outlined : Icons.tag,
              size: 20,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                link.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge,
              ),
            ),
            const SizedBox(width: 12),
            MoodFace(score: score, size: 28),
            const SizedBox(width: 6),
            Text(word, style: theme.textTheme.bodyMedium),
            const SizedBox(width: 12),
            Text(
              entries,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
