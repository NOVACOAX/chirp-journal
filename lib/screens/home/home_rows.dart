import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/other/entry_list.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/home_rows.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/local_thumbnail.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

/// The cards row at the top of Home: On This Day entries first, then pinned
/// ones, in one row to save vertical space. Hidden when both are empty.
/// An entry that is both shows once, in its On This Day spot.
class HomeCardsRow extends StatelessWidget {
  const HomeCardsRow({
    super.key,
    required this.onThisDay,
    required this.pinned,
    required this.today,
  });

  final List<JournalModel> onThisDay;
  final List<JournalModel> pinned;
  final DateTime today;

  static const double _gap = 12;
  static const double _padding = 16;

  @override
  Widget build(BuildContext context) {
    final shownIds = {for (final entry in onThisDay) entry.id};
    final pinnedOnly = [
      for (final entry in pinned)
        if (!shownIds.contains(entry.id)) entry,
    ];
    if (onThisDay.isEmpty && pinnedOnly.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final header = onThisDay.isNotEmpty
        ? Row(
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
          )
        : Padding(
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
          );

    // * Cards, with a divider between the On This Day and pinned groups.
    final items = <Widget Function(double width, double height)>[
      for (final entry in onThisDay)
        (w, h) => SizedBox(
          width: w,
          child: EntryCard(entry: entry, today: today, showPin: entry.pinned),
        ),
      if (onThisDay.isNotEmpty && pinnedOnly.isNotEmpty)
        (w, h) => Center(
          child: Container(
            width: 1,
            height: h * 0.6,
            color: theme.colorScheme.outlineVariant,
          ),
        ),
      for (final entry in pinnedOnly)
        (w, h) => SizedBox(
          width: w,
          child: EntryCard(entry: entry, today: today, showPin: true),
        ),
    ];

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
                itemCount: items.length,
                separatorBuilder: (_, _) => const SizedBox(width: _gap),
                itemBuilder: (context, index) =>
                    items[index](cardWidth, cardHeight),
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
  const EntryCard({
    super.key,
    required this.entry,
    required this.today,
    this.showPin = false,
  });

  final JournalModel entry;
  final DateTime today;

  /// Shows a pin in the top right corner.
  final bool showPin;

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
    // * A card with a mood and no photo is a soft tint of the mood colour with
    // * normal text on it. Otherwise it is a color dark enough for white text
    // * in both themes (a photo sits under a dark scrim, so it stays white).
    final mood = moodColor(entry, theme.brightness);
    final tinted = photo == null && mood != null;
    final background = tinted
        ? moodTint(mood, scheme.surface)
        : theme.brightness == Brightness.dark
        ? scheme.primaryContainer
        : scheme.primary;
    final ink = tinted ? scheme.onSurface : Colors.white;
    final moodLabel = moodWord(entry);
    final text = plainTextFromDelta(entry.json).trim();
    final written = entry.timestamp;

    return Semantics(
      button: true,
      label: [
        if (showPin) 'Pinned',
        if (moodLabel != null) 'Mood: $moodLabel',
        if (entry.isRant) 'Rant',
        if (entry.isTea) 'Tea',
        if (entry.inVault) 'In the vault',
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
                      colors: [
                        Color(0xD9000000),
                        Color(0x99000000),
                        Color(0xB3000000),
                      ],
                    ),
                  ),
                ),
              ],
              if (showPin)
                Positioned(
                  top: 10,
                  right: 10,
                  child: Icon(
                    Icons.push_pin,
                    size: 16,
                    color: ink.withValues(alpha: 0.85),
                  ),
                ),
              Padding(
                padding: EdgeInsets.fromLTRB(14, 14, showPin ? 30 : 14, 14),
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
                              ? ink.withValues(alpha: 0.7)
                              : ink,
                          fontWeight: FontWeight.w500,
                          height: 1.3,
                        ),
                      ),
                    ),
                    if (written != null)
                      Row(
                        children: [
                          EntryKindMark(
                            entry: entry,
                            size: 16,
                            color: ink.withValues(alpha: 0.85),
                          ),
                          Expanded(
                            child: Text(
                              writtenAgoLabel(written, today),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: ink.withValues(alpha: 0.85),
                              ),
                            ),
                          ),
                        ],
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
