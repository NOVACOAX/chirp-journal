import 'package:chirp_journal/services/mood_stats.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:flutter/material.dart';

/// One row per feeling: its name, a bar in its colour as long as its share
/// of the most common named feeling, and the count beside the bar.
class FeelingBars extends StatelessWidget {
  const FeelingBars({super.key, required this.counts});

  /// Most common first, as `feelingCounts` returns them.
  final List<FeelingCount> counts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // * Bars scale to the most common named feeling. "Other" folds several
    // * together, so it may be longer; it then fills the row.
    int largest(Iterable<FeelingCount> cs) =>
        cs.fold<int>(0, (m, c) => c.count > m ? c.count : m);
    final named = largest(counts.where((c) => c.id != 'other'));
    final most = named > 0 ? named : largest(counts);
    return Table(
      columnWidths: const {0: IntrinsicColumnWidth(), 1: FlexColumnWidth()},
      defaultVerticalAlignment: TableCellVerticalAlignment.middle,
      children: [
        for (final c in counts)
          TableRow(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 6, 12, 6),
                child: Text(_label(c.id), style: theme.textTheme.bodyMedium),
              ),
              LayoutBuilder(
                builder: (context, constraints) {
                  // * Leave room for the count after the longest bar.
                  final room = (constraints.maxWidth - 40).clamp(
                    0.0,
                    double.infinity,
                  );
                  final width = most == 0
                      ? 0.0
                      : room * (c.count / most).clamp(0.0, 1.0);
                  return Row(
                    children: [
                      SizedBox(
                        key: ValueKey('feeling-bar-${c.id}'),
                        width: width < 4 ? 4 : width,
                        height: 12,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: _color(c.id, theme),
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text('${c.count}', style: theme.textTheme.bodyMedium),
                    ],
                  );
                },
              ),
            ],
          ),
      ],
    );
  }

  static String _label(String id) {
    if (id == 'other') return 'Other';
    final feeling = feelingById(id);
    if (feeling != null) return feeling.label;
    return id.isEmpty ? id : id[0].toUpperCase() + id.substring(1);
  }

  /// The feeling's score colour; "Other" and ids this build doesn't know use
  /// the theme's outline colour.
  static Color _color(String id, ThemeData theme) {
    final feeling = feelingById(id);
    final mood = feeling == null ? null : moodScore(feeling.score);
    return mood?.color(theme.brightness) ?? theme.colorScheme.outline;
  }
}
