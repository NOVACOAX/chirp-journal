import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/journal/journal_page.dart';
import 'package:chirp_journal/screens/map/map_data.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/widgets/mood/mood_face.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// The entries under one stack of pins, newest first.
class StackSheet extends StatelessWidget {
  const StackSheet({super.key, required this.entries, this.onOpen = openEntry});

  final List<JournalModel> entries;
  final Future<void> Function(String id) onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byId = {for (final e in entries) e.id!: e};
    final ids = stackOrder(entries);
    final when = DateFormat.yMMMEd().add_jm();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text(
            '${ids.length} entries here',
            style: theme.textTheme.titleMedium,
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final id in ids)
                Builder(
                  builder: (_) {
                    final e = byId[id]!;
                    final text = plainTextFromDelta(e.json).trim();
                    final firstLine = text.split('\n').first;
                    return ListTile(
                      leading: e.mood != null
                          ? MoodFace(score: e.mood!, size: 36)
                          : const Icon(Icons.place_outlined),
                      title: Text(
                        firstLine.isEmpty ? 'No text' : firstLine,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        [
                          if (e.timestamp != null) when.format(e.timestamp!),
                          if (e.address?.trim().isNotEmpty ?? false)
                            e.address!.trim(),
                        ].join(' · '),
                      ),
                      onTap: () {
                        Navigator.of(context).maybePop();
                        onOpen(id);
                      },
                    );
                  },
                ),
            ],
          ),
        ),
      ],
    );
  }
}
