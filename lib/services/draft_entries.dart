import 'dart:async';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Entries that live only in memory until the user keeps them (rants).
///
/// A draft is edited with the normal editor, but
/// `JournalEntriesController.saveEntriesToLocalStorage` routes its saves
/// here instead of Hive, so it is never stored or synced. Media added to a
/// draft is saved to the normal media folders (the viewers look files up
/// there by name) and recorded as pending in SharedPreferences under the
/// draft's id: keeping the draft forgets its items, letting it go deletes
/// its files, and the start-up sweep deletes any left behind if the app was
/// killed mid-rant. Two rants open at once never touch each other's media.
class DraftEntries {
  DraftEntries._();

  static final Map<String, JournalModel> _drafts = {};

  /// SharedPreferences key: `"<draftId>|<image|video|audio>:<fileName>"`
  /// strings. Older builds wrote `"<type>:<fileName>"` without the draft
  /// id; the start-up sweep treats those as orphans.
  static const pendingMediaKey = 'rantPendingMedia';

  /// Starts holding [entry] as a draft.
  static void start(JournalModel entry) {
    _drafts[entry.id!] = entry;
    entryRevision.value++;
  }

  static bool isDraft(String id) => _drafts.containsKey(id);

  /// Whether any draft is open. Analytics stays quiet while one is.
  static bool get hasOpen => _drafts.isNotEmpty;

  static JournalModel? get(String id) => _drafts[id];

  /// Every open draft.
  static Iterable<JournalModel> get all => _drafts.values;

  /// Stores the latest copy of a draft and tells the editor's widgets.
  static void update(JournalModel entry) {
    _drafts[entry.id!] = entry;
    entryRevision.value++;
  }

  /// Stops holding the draft and returns it, to keep or let go.
  static JournalModel? take(String id) {
    final entry = _drafts.remove(id);
    if (entry != null) entryRevision.value++;
    return entry;
  }

  /// Records a media file saved for draft [draftId], so it can be deleted
  /// later. Called before the file is copied in, so a kill part-way leaves
  /// a name the sweep can clean up, never an untracked file.
  static Future<void> trackMedia(
    String draftId,
    MediaType type,
    String fileName,
  ) => _edit((pending) => [...pending, '$draftId|${type.name}:$fileName']);

  /// Tracks [names], about to be saved for [entry], if [entry] is a draft.
  /// The editor calls this wherever it adds media to the entry it's
  /// editing, before copying the files in.
  static Future<void> trackIfDraft(
    JournalModel? entry,
    Filetype kind,
    Iterable<String> names,
  ) async {
    final id = entry?.id;
    if (id == null || !isDraft(id)) return;
    final type = switch (kind) {
      Filetype.image => MediaType.image,
      Filetype.video => MediaType.video,
      Filetype.audio => MediaType.audio,
      Filetype.doc => null,
    };
    if (type == null) return;
    for (final name in names) {
      await trackMedia(id, type, name);
    }
  }

  /// Draft [draftId] was kept: its media now belongs to a saved entry.
  /// Other drafts' media stays tracked.
  static Future<void> keepMedia(String draftId) => _edit(
    (pending) => [
      for (final item in pending)
        if (_parse(item)?.draftId != draftId) item,
    ],
  );

  /// Draft [draftId] was let go: deletes its media (and the video
  /// thumbnails made for it). Other drafts' media is left alone.
  static Future<void> discardMedia(String draftId) =>
      _discardWhere((id) => id == draftId);

  /// Deletes the pending media of every draft [drop] picks, and forgets it.
  static Future<void> _discardWhere(bool Function(String draftId) drop) =>
      _edit((pending) async {
        final still = <String>[];
        for (final item in pending) {
          final media = _parse(item);
          final id = media?.draftId;
          if (media == null || id == null || !drop(id)) {
            if (media != null) still.add(item);
            continue;
          }
          await _delete(media.type, media.name);
        }
        return still;
      });

  /// Deletes pending media of drafts no longer open that no entry in [all]
  /// lists, left behind if the app was killed mid-rant. Items from older
  /// builds (no draft id) are orphans unless an entry or open draft lists
  /// them. Run once after the journal box opens.
  static Future<void> sweepOnStart(Iterable<JournalModel> all) =>
      _edit((pending) async {
        if (pending.isEmpty) return pending;
        final listed = _names(all);
        final inDrafts = _names(_drafts.values);
        final still = <String>[];
        for (final item in pending) {
          final media = _parse(item);
          if (media == null) continue;
          final id = media.draftId;
          final name = '${media.type.name}:${media.name}';
          if (id != null ? isDraft(id) : inDrafts.contains(name)) {
            still.add(item);
          } else if (!listed.contains(name)) {
            await _delete(media.type, media.name);
          }
        }
        return still;
      });

  /// Sign-out: drops every open draft and deletes their media. Not a
  /// let-go, so nothing is logged.
  static Future<void> discardAll() async {
    if (_drafts.isEmpty) return;
    final ids = _drafts.keys.toSet();
    _drafts.clear();
    entryRevision.value++;
    await _discardWhere(ids.contains);
  }

  /// Forgets every draft. Doesn't touch the pending media list.
  @visibleForTesting
  static void reset() {
    _drafts.clear();
    _tail = null;
  }

  /// Deletes one pending file, and a video's cached thumbnail. Never
  /// throws: a failed delete mustn't stop the rest of the batch.
  static Future<void> _delete(Filetype type, String name) async {
    try {
      await AppFunctions().deleteFile(name: name, type: type);
      if (type == Filetype.video) {
        await AppFunctions().deleteVideoThumbnail(name);
      }
    } catch (e) {
      if (kDebugMode) print('Could not delete pending media: $e');
    }
  }

  /// Every media file [entries] list, as `"<type>:<name>"` strings.
  static Set<String> _names(Iterable<JournalModel> entries) => {
    for (final entry in entries) ...[
      for (final name in entry.images ?? const []) 'image:$name',
      for (final name in entry.videos ?? const []) 'video:$name',
      for (final name in entry.audio ?? const []) 'audio:$name',
    ],
  };

  static ({String? draftId, Filetype type, String name})? _parse(String item) {
    final bar = item.indexOf('|');
    final draftId = bar < 0 ? null : item.substring(0, bar);
    if (draftId != null && draftId.isEmpty) return null;
    final rest = bar < 0 ? item : item.substring(bar + 1);
    final colon = rest.indexOf(':');
    if (colon <= 0 || colon == rest.length - 1) return null;
    final type = switch (rest.substring(0, colon)) {
      'image' => Filetype.image,
      'video' => Filetype.video,
      'audio' => Filetype.audio,
      _ => null,
    };
    if (type == null) return null;
    return (draftId: draftId, type: type, name: rest.substring(colon + 1));
  }

  /// Runs list edits one at a time, so concurrent adds aren't lost. Null
  /// when no edit is running, so the next one starts straight away rather
  /// than waiting on a finished future (which, in tests, may belong to an
  /// earlier test's zone and never call back).
  static Future<void>? _tail;

  static Future<void> _edit(
    FutureOr<List<String>> Function(List<String> pending) change,
  ) {
    Future<void> run() async {
      final prefs = await SharedPreferences.getInstance();
      final pending = prefs.getStringList(pendingMediaKey) ?? const [];
      final updated = await change(pending);
      if (updated.isEmpty) {
        await prefs.remove(pendingMediaKey);
      } else {
        await prefs.setStringList(pendingMediaKey, updated);
      }
    }

    final previous = _tail;
    final next = previous == null ? run() : previous.then((_) => run());
    // * A failed edit mustn't block the ones after it.
    late final Future<void> tail;
    tail = next
        .catchError((Object e) {
          if (kDebugMode) print('Pending media edit failed: $e');
        })
        .whenComplete(() {
          if (identical(_tail, tail)) _tail = null;
        });
    _tail = tail;
    return next;
  }
}
