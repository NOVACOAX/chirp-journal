import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/other/entry_list.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/home_rows.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/local_thumbnail.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

/// On This Day: entries from today's date in past years. Hidden when there
/// are none.
class OnThisDayRow extends StatelessWidget {
  const OnThisDayRow({super.key, required this.entries, required this.today});

  final List<JournalModel> entries;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return _Row(
      header: Row(
        children: [
          Text('On This Day', style: theme.textTheme.titleMedium),
          const SizedBox(width: 8),
          Chip(
            label: Text(DateFormat.MMMd().format(today)),
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
          ),
          const Spacer(),
          TextButton(
            onPressed: () => Get.to(() => OnThisDayScreen(today: today)),
            child: const Text('See more'),
          ),
        ],
      ),
      entries: entries,
      today: today,
    );
  }
}

/// Pinned entries. Hidden when nothing is pinned.
class PinnedRow extends StatelessWidget {
  const PinnedRow({super.key, required this.entries, required this.today});

  final List<JournalModel> entries;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return _Row(
      header: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Icon(
              Icons.push_pin,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text('Pinned', style: theme.textTheme.titleMedium),
          ],
        ),
      ),
      entries: entries,
      today: today,
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.header,
    required this.entries,
    required this.today,
  });

  final Widget header;
  final List<JournalModel> entries;
  final DateTime today;

  static const double _gap = 12;
  static const double _padding = 16;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // * About 2.4 cards fit, so the next one always peeks in from the
        // * right edge.
        final cardWidth = ((constraints.maxWidth - _padding) / 2.4 - _gap)
            .clamp(130.0, 220.0);
        final cardHeight = cardWidth * 1.35;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _padding),
              child: header,
            ),
            SizedBox(
              height: cardHeight,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: _padding),
                itemCount: entries.length,
                separatorBuilder: (_, _) => const SizedBox(width: _gap),
                itemBuilder: (context, index) => SizedBox(
                  width: cardWidth,
                  child: EntryCard(entry: entries[index], today: today),
                ),
              ),
            ),
            const SizedBox(height: 16),
          ],
        );
      },
    );
  }
}

/// A tall card for one entry: its first photo under a dark scrim (or a
/// solid theme color), the start of its text, and when it was written.
class EntryCard extends StatelessWidget {
  const EntryCard({super.key, required this.entry, required this.today});

  final JournalModel entry;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final photo = entry.images?.isNotEmpty ?? false
        ? AppFunctions().getFilePath(
            type: Filetype.image,
            name: entry.images!.first,
          )
        : null;
    // * A color dark enough for white text in both themes.
    // TODO(phase-3): use the mood color when the entry has a mood.
    final background = theme.brightness == Brightness.dark
        ? scheme.primaryContainer
        : scheme.primary;
    final text = plainTextFromDelta(entry.json).trim();
    final written = entry.timestamp;
    const white = Colors.white;

    return Semantics(
      button: true,
      label: [
        if (written != null) writtenAgoLabel(written, today),
        if (text.isNotEmpty) text,
      ].join('. '),
      excludeSemantics: true,
      child: Material(
        color: background,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: InkWell(
          onTap: () => selectedEntryId.value = entry.id!,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (photo != null) ...[
                LocalThumbnail(imagePath: photo, cacheWidth: 400),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0xB3000000), Color(0x59000000)],
                    ),
                  ),
                ),
              ],
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        text.isEmpty ? 'No text' : text,
                        maxLines: 5,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: text.isEmpty
                              ? white.withValues(alpha: 0.7)
                              : white,
                          fontWeight: FontWeight.w500,
                          height: 1.3,
                        ),
                      ),
                    ),
                    if (written != null)
                      Text(
                        writtenAgoLabel(written, today),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: white.withValues(alpha: 0.85),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Every entry written on [today]'s date in past years.
class OnThisDayScreen extends StatelessWidget {
  const OnThisDayScreen({super.key, required this.today});

  final DateTime today;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('On This Day · ${DateFormat.MMMd().format(today)}'),
      ),
      body: Obx(() {
        final entries = onThisDayEntries(journalEntriesList, today);
        if (entries.isEmpty) {
          return const Center(child: Text('Nothing written on this date yet.'));
        }
        return ListView.separated(
          itemCount: entries.length,
          separatorBuilder: (_, _) => const Divider(),
          itemBuilder: (context, index) {
            final entry = entries[index];
            return InkWell(
              onTap: () {
                // * Home shows the selected entry, so go back first.
                Navigator.of(context).pop();
                selectedEntryId.value = entry.id!;
              },
              child: EntryListWidget(entry: entry),
            );
          },
        );
      }),
    );
  }
}
