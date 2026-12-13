import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/vault/vault_entries.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:collection/collection.dart';

/// Finds an entry by id wherever it lives: an unsaved draft first, then an
/// opened vault entry, then every saved entry (waiting and sealed ones
/// included). Use this for any lookup by id; [journalEntriesList] leaves
/// hidden entries out.
JournalModel? findEntry(String id) {
  return DraftEntries.get(id) ??
      VaultEntries.get(id) ??
      allJournalEntries.firstWhereOrNull((entry) => entry.id == id);
}
