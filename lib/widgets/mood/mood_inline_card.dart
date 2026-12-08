import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/widgets/mood/mood_picker.dart';
import 'package:chirp_journal/widgets/mood/mood_sheet.dart';
import 'package:flutter/material.dart';

/// The new-entry prompt for the two-pane layout, where leaving an entry
/// doesn't pop: the mood picker in a card at the bottom of the editor.
/// Changes save as they are made; closing counts as Skip.
class MoodInlineCard extends StatefulWidget {
  const MoodInlineCard({
    super.key,
    required this.entry,
    required this.onClose,
    this.onChanged,
    this.save = saveMood,
  });

  final JournalModel entry;
  final VoidCallback onClose;

  /// After each change is applied, so the editor can redraw its mood button.
  final VoidCallback? onChanged;
  final Future<void> Function(JournalModel entry) save;

  @override
  State<MoodInlineCard> createState() => _MoodInlineCardState();
}

class _MoodInlineCardState extends State<MoodInlineCard> {
  void _change(void Function(JournalModel e) apply) {
    setState(() => apply(widget.entry));
    widget.save(widget.entry);
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = theme.colorScheme.surfaceContainerLow;
    return Card(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      color: surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 4),
                    child: Text(
                      'How did today feel?',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: widget.onClose,
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(right: 8),
                child: MoodPicker(
                  score: widget.entry.mood,
                  feelings: widget.entry.feelings,
                  surface: surface,
                  onScore: (v) => _change((e) => e.mood = v),
                  onFeelings: (v) => _change((e) => e.feelings = v),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
