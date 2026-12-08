/// Ids of entries created since sign-in, so the editor knows which ones to
/// ask a mood for when the user leaves them. In memory only: an app restart
/// or sign-out forgets them, and re-opened entries are never asked.
class NewEntries {
  NewEntries._();

  static final Set<String> _ids = {};

  static void mark(String id) => _ids.add(id);

  static bool isNew(String id) => _ids.contains(id);

  /// The prompt was shown or skipped for [id]: don't ask again.
  static void clear(String id) => _ids.remove(id);

  /// Sign-out.
  static void clearAll() => _ids.clear();
}
