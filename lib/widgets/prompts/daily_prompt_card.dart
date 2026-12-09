import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';

/// Whether Home shows today's prompt: the setting is on and nothing has
/// been written today yet.
bool showDailyPromptCard(
  Iterable<JournalModel> entries,
  DateTime now, {
  required bool settingOn,
}) {
  if (!settingOn) return false;
  for (final e in entries) {
    final at = e.timestamp;
    if (at == null || e.isDeleted) continue;
    if (at.year == now.year && at.month == now.month && at.day == now.day) {
      return false;
    }
  }
  return true;
}

/// Today's prompt at the top of Home. Tapping it starts an entry from it.
class DailyPromptCard extends StatelessWidget {
  const DailyPromptCard({
    super.key,
    required this.prompt,
    required this.onWrite,
  });

  final Prompt prompt;
  final VoidCallback onWrite;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Card.filled(
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerHigh,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onWrite,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 16, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const ExcludeSemantics(
                  child: NibMascot(animation: NibAnimation.thinking, size: 56),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "Today's prompt",
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        prompt.text,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: FilledButton.tonal(
                          onPressed: onWrite,
                          child: const Text('Write'),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
