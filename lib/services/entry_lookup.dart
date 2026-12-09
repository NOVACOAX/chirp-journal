import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:collection/collection.dart';

/// Finds an entry by id wherever it lives: an unsaved draft first, then
/// every saved entry, private ones included. Use this for any lookup by
/// id; [journalEntriesList] leaves private entries out.
JournalModel? findEntry(String id) {
  return DraftEntries.get(id) ??
      allJournalEntries.firstWhereOrNull((entry) => entry.id == id);
}
