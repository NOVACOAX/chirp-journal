import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/mood/mood_sheet.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

/// Whether leaving [entry] should ask for a mood: the setting is on, the
/// entry was created in this session, isn't deleted, has no score and no
/// feelings, and has text or media.
bool shouldAskForMood(
  JournalModel entry, {
  required bool settingOn,
  required bool isNew,
}) {
  if (!settingOn || !isNew || entry.isDeleted) return false;
  if (entry.mood != null || entry.feelings.isNotEmpty) return false;
  final hasMedia =
      (entry.images?.isNotEmpty ?? false) ||
      (entry.videos?.isNotEmpty ?? false) ||
      (entry.audio?.isNotEmpty ?? false);
  return hasMedia || plainTextFromDelta(entry.json).trim().isNotEmpty;
}

/// Called as the user leaves entry [entryId] on a phone: shows the mood
/// sheet with Skip when [shouldAskForMood] says so. Either way the entry is
/// never asked again.
Future<void> maybeAskForMood(BuildContext context, String entryId) async {
  if (entryId.isEmpty) return;
  final entry = journalEntriesList.firstWhereOrNull((e) => e.id == entryId);
  try {
    if (entry != null &&
        shouldAskForMood(
          entry,
          settingOn: appData.value.askMoodOnNewEntry,
          isNew: NewEntries.isNew(entryId),
        )) {
      await showMoodSheet(context, entry, prompted: true);
    }
  } finally {
    NewEntries.clear(entryId);
  }
}
