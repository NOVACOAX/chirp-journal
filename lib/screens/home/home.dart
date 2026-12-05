import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/screens/other/entry_list.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:sticky_headers/sticky_headers.dart';
import 'package:collection/collection.dart'; // For groupBy
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/functions.dart';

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
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.manual,
        overlays: [SystemUiOverlay.bottom, SystemUiOverlay.top]);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Obx(() {
        //* Group entries by "month year" string
        Map<String, List<JournalModel>> groupedEntries =
            groupBy(journalEntriesList, (JournalModel entry) {
          final month = AppFunctions().formatFirebaseTimestamp(
              Timestamp.fromDate(entry.timestamp!), TimeFormatType.month);
          final year = AppFunctions().formatFirebaseTimestamp(
              Timestamp.fromDate(entry.timestamp!), TimeFormatType.year);
          return '$month $year';
        });

        //* Build sticky header sections for each group
        List<Widget> sections = groupedEntries.entries.map((group) {
          return StickyHeader(
            header: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
              color: Get.theme.colorScheme.surfaceContainerHighest,
              child: Text(
                group.key,
                style: Get.theme.textTheme.titleSmall
                    ?.copyWith(color: Get.theme.colorScheme.onSurfaceVariant),
              ),
            ),
            content: Column(
              children: group.value.map((entry) {
                return Column(
                  children: [
                    GestureDetector(
                      // key: ValueKey(index),
                      onLongPress: () {
                        if (widget.selectedEntries == null) return;
                        if (widget.selectedEntries?.isNotEmpty ?? false) return;
                        if (widget.selectedEntries != null &&
                            widget.selectedEntries!.contains(entry)) {
                          List<JournalModel> updatedEntries = [
                            ...(widget.selectedEntries ?? [])
                                .cast<JournalModel>()
                          ];
                          updatedEntries.remove(entry);
                          if (widget.updatedSelectedEntries == null) return;
                          widget.updatedSelectedEntries!(updatedEntries);
                        } else {
                          List<JournalModel> updatedEntries = [
                            ...(widget.selectedEntries ?? [])
                                .cast<JournalModel>(),
                            entry,
                          ];
                          if (widget.updatedSelectedEntries == null) return;
                          widget.updatedSelectedEntries!(updatedEntries);
                        }
                      },
                      child: InkWell(
                        onTap: () {
                          if (widget.selectedEntries?.isEmpty ?? true) {
                            selectedEntryId.value = entry.id!;
                          } else {
                            if (widget.selectedEntries != null &&
                                widget.selectedEntries!.contains(entry)) {
                              List<JournalModel> updatedEntries = [
                                ...(widget.selectedEntries ?? [])
                                    .cast<JournalModel>()
                              ];
                              updatedEntries.remove(entry);
                              if (widget.updatedSelectedEntries == null) return;
                              widget.updatedSelectedEntries!(updatedEntries);
                            } else {
                              List<JournalModel> updatedEntries = [
                                ...(widget.selectedEntries ?? [])
                                    .cast<JournalModel>(),
                                entry,
                              ];
                              if (widget.updatedSelectedEntries == null) return;
                              widget.updatedSelectedEntries!(updatedEntries);
                            }
                          }
                        },
                        child: EntryListWidget(
                          entry: entry,
                          selected: (widget.selectedEntries != null &&
                                  widget.selectedEntries!.contains(entry)) ||
                              selectedEntryId.value == entry.id,
                        ),
                      ),
                    ),
                    const Divider(),
                  ],
                );
              }).toList(),
            ),
          );
        }).toList();

        return ListView.builder(
          // * Use a key that doesn't force a rebuild every time
          key: const PageStorageKey('journalEntries'),
          padding: EdgeInsets.zero,
          itemCount: sections.length,
          itemBuilder: (context, index) {
            return sections[index];
          },
        );
      }),
    );
  }
}
