import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/search_index.dart';

/// Ids of entries created since sign-in, so the editor knows which ones to
/// ask a mood for when the user leaves them, and which ones to throw away
/// if they are left empty. In memory only: an app restart or sign-out
/// forgets them, and re-opened entries are never asked.
class NewEntries {
  NewEntries._();

  /// Still to be asked for a mood.
  static final Set<String> _ids = {};

  /// Created this session, asked or not.
  static final Set<String> _created = {};

  /// Being moved from the wrapper's pane into a route by `openEntry`.
  static final Set<String> _reopening = {};

  static void mark(String id) {
    _ids.add(id);
    _created.add(id);
  }

  /// Made on this phone this session but never asked for a mood (a clip).
  static void markCreated(String id) => _created.add(id);

  static bool isNew(String id) => _ids.contains(id);

  /// Whether [id] was created this session, even once it has been asked.
  static bool isCreated(String id) => _created.contains(id);

  /// The prompt was shown or skipped for [id]: don't ask again.
  static void clear(String id) => _ids.remove(id);

  /// [id]'s editor is about to close only to open again somewhere else, so
  /// closing it must not throw the entry away.
  static void reopening(String id) => _reopening.add(id);

  /// Whether [id] was marked [reopening], and forgets the mark.
  static bool takeReopening(String id) => _reopening.remove(id);

  /// Sign-out.
  static void clearAll() {
    _ids.clear();
    _created.clear();
    _reopening.clear();
  }
}

/// Whether [entry] holds nothing worth keeping: no text, media, mood,
/// feelings, labels or people. A prompt alone doesn't count.
bool isBlankEntry(JournalModel entry) {
  if (entry.mood != null || entry.feelings.isNotEmpty) return false;
  if (entry.labels?.isNotEmpty ?? false) return false;
  if (entry.people.isNotEmpty) return false;
  if ((entry.images?.isNotEmpty ?? false) ||
      (entry.videos?.isNotEmpty ?? false) ||
      (entry.audio?.isNotEmpty ?? false)) {
    return false;
  }
  return plainTextFromDelta(entry.json).trim().isEmpty;
}
