import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:chirp_journal/widgets/nib/nib_empty_state.dart';
import 'package:chirp_journal/widgets/people/persona_ask_card.dart';
import 'package:chirp_journal/screens/home/home_rows.dart';
import 'package:chirp_journal/screens/other/entry_list.dart';
import 'package:chirp_journal/services/home_rows.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:collection/collection.dart'; // For groupBy
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/app_actions.dart';
import 'package:chirp_journal/services/prompts.dart';
import 'package:chirp_journal/widgets/prompts/daily_prompt_card.dart';

class Home extends StatefulWidget {
  final List<JournalModel>? selectedEntries;
  final void Function(List<JournalModel>)? updatedSelectedEntries;
  const Home({
    super.key,
    this.selectedEntries = const [],
    this.updatedSelectedEntries,
  });

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  @override
  Widget build(BuildContext context) {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.bottom, SystemUiOverlay.top],
    );

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Obx(() {
        // * Read here, not in the lazy item builder: Obx only tracks reads
        // * made while this closure runs.
        final selectedId = selectedEntryId.value;

        if (journalEntriesList.isEmpty) {
          return const NibEmptyState(
            motion: NibAnimation.hello,
            title: 'Your journal is empty',
            body: 'Tap + to write your first entry. A few lines is enough.',
          );
        }

        //* Group entries by "month year" string
        Map<String, List<JournalModel>> groupedEntries = groupBy(
          journalEntriesList,
          (JournalModel entry) {
            final month = AppFunctions().formatFirebaseTimestamp(
              Timestamp.fromDate(entry.timestamp!),
              TimeFormatType.month,
            );
            final year = AppFunctions().formatFirebaseTimestamp(
              Timestamp.fromDate(entry.timestamp!),
              TimeFormatType.year,
            );
            return '$month $year';
          },
        );

        // * Pinned entries also stay in their month, so the timeline has
        // * no gaps.
        final now = DateTime.now();
        final pinned = journalEntriesList.where((e) => e.pinned).toList();
        final onThisDay = onThisDayEntries(journalEntriesList, now);

        // * One sliver group per month: the header stays pinned until the
        // * next month pushes it off, and entries build lazily as they scroll
        // * in. (A Column per month built, and started thumbnails for, every
        // * entry in the month at once.)
        return CustomScrollView(
          // * Use a key that doesn't force a rebuild every time
          key: const PageStorageKey('journalEntries'),
          slivers: [
            if (showDailyPromptCard(
              journalEntriesList,
              now,
              settingOn: appData.value.showDailyPrompt,
            ))
              SliverToBoxAdapter(child: _dailyPrompt(now)),
            const SliverToBoxAdapter(child: PersonaAskCard()),
            if (onThisDay.isNotEmpty || pinned.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: HomeCardsRow(
                    onThisDay: onThisDay,
                    pinned: pinned,
                    today: now,
                  ),
                ),
              ),
            for (final group in groupedEntries.entries)
              _section(
                header: group.key,
                entries: group.value,
                selectedId: selectedId,
              ),
          ],
        );
      }),
    );
  }

  Widget _dailyPrompt(DateTime now) {
    final prompt = promptForDay(
      now,
      lean: moodLean(journalEntriesList, now),
      entries: journalEntriesList,
    );
    return DailyPromptCard(
      prompt: prompt,
      onWrite: () => AppActions.startEntryFromPrompt(
        prompt.id,
        button: NewEntryButtonType.prompt,
      ),
    );
  }

  Widget _section({
    required String header,
    required List<JournalModel> entries,
    required String selectedId,
  }) {
    return SliverMainAxisGroup(
      slivers: [
        PinnedHeaderSliver(
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
            color: Get.theme.colorScheme.surfaceContainerHighest,
            child: Text(
              header,
              style: Get.theme.textTheme.titleSmall?.copyWith(
                color: Get.theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        SliverList.builder(
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final entry = entries[index];
            return Column(
              key: ValueKey(entry.id),
              children: [
                GestureDetector(
                  onLongPress: () {
                    if (widget.selectedEntries == null) return;
                    if (widget.selectedEntries?.isNotEmpty ?? false) {
                      return;
                    }
                    _toggleSelection(entry);
                  },
                  child: InkWell(
                    onTap: () {
                      if (widget.selectedEntries?.isEmpty ?? true) {
                        selectedEntryId.value = entry.id!;
                      } else {
                        _toggleSelection(entry);
                      }
                    },
                    child: EntryListWidget(
                      entry: entry,
                      selected:
                          (widget.selectedEntries != null &&
                              widget.selectedEntries!.contains(entry)) ||
                          selectedId == entry.id,
                    ),
                  ),
                ),
                const Divider(),
              ],
            );
          },
        ),
      ],
    );
  }

  /// Adds [entry] to the multi-selection, or removes it if already selected.
  void _toggleSelection(JournalModel entry) {
    final update = widget.updatedSelectedEntries;
    if (update == null) return;
    final updatedEntries = [
      ...(widget.selectedEntries ?? const <JournalModel>[]),
    ];
    if (!updatedEntries.remove(entry)) updatedEntries.add(entry);
    update(updatedEntries);
  }
}
