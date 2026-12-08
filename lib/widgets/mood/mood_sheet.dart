import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/widgets/mood/mood_picker.dart';
import 'package:flutter/material.dart';
import 'package:get_storage/get_storage.dart';

/// GetStorage key: how many times the prompt has shown the settings hint.
const String moodPromptHintCountKey = 'moodPromptHintCount';
const int _hintShows = 3;

/// Saves the entry after a mood change. Bumps `updatedAt` so sync sends it.
Future<void> saveMood(JournalModel entry) =>
    JournalEntriesController.instance.saveEntriesToLocalStorage(entry);

/// Opens the mood sheet for [entry]. Every change is saved as it is made;
/// Done (and Skip, when [prompted]) only close it.
Future<void> showMoodSheet(
  BuildContext context,
  JournalModel entry, {
  bool prompted = false,
}) {
  var hint = false;
  if (prompted) {
    final storage = GetStorage();
    final shown = storage.read<int>(moodPromptHintCountKey) ?? 0;
    if (shown < _hintShows) {
      hint = true;
      storage.write(moodPromptHintCountKey, shown + 1);
    }
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (context) =>
        MoodSheet(entry: entry, prompted: prompted, showHint: hint),
  );
}

/// The sheet's content. Public so it can be shown or tested on its own.
class MoodSheet extends StatefulWidget {
  const MoodSheet({
    super.key,
    required this.entry,
    this.prompted = false,
    this.showHint = false,
    this.save = saveMood,
  });

  final JournalModel entry;
  final bool prompted;
  final bool showHint;
  final Future<void> Function(JournalModel entry) save;

  @override
  State<MoodSheet> createState() => _MoodSheetState();
}

class _MoodSheetState extends State<MoodSheet> {
  void _change(void Function(JournalModel e) apply) {
    setState(() => apply(widget.entry));
    widget.save(widget.entry);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface =
        theme.bottomSheetTheme.modalBackgroundColor ??
        theme.bottomSheetTheme.backgroundColor ??
        theme.colorScheme.surfaceContainerLow;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 16),
            child: Text(
              'How did today feel?',
              style: theme.textTheme.titleLarge,
            ),
          ),
          MoodPicker(
            score: widget.entry.mood,
            feelings: widget.entry.feelings,
            surface: surface,
            onScore: (v) => _change((e) => e.mood = v),
            onFeelings: (v) => _change((e) => e.feelings = v),
          ),
          const SizedBox(height: 16),
          if (widget.showHint)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                'You can turn this off in Settings → Appearance.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (widget.prompted)
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Skip'),
                ),
              const SizedBox(width: 8),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Done'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
