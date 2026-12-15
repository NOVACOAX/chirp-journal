import 'dart:async';
import 'dart:convert';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/chat_context.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/services/sync/sync_backend.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';

export 'package:chirp_journal/services/sync/sync_backend.dart'
    show PeopleRecords, mergePeople, peopleFromPayload, peoplePayload;

/// A page Nib keeps about someone, made only after the writer said yes.
class Persona {
  Persona({
    required this.id,
    required this.name,
    this.notes = '',
    this.summary,
    this.entryIds = const [],
    required this.updatedAt,
    this.deletedAt,
  });

  final String id, name;
  String notes;

  /// "What your journal says", written on this phone; never synced.
  String? summary;

  /// Entries the summary was written from.
  List<String> entryIds;
  DateTime updatedAt;
  DateTime? deletedAt;
}

/// How many entries mention each name: tea `people` plus names the chat
/// model found ([extracted], entry id → names). Names match ignoring case;
/// the first spelling seen is kept. A found name counts only when the entry
/// really says it: the model sometimes makes names up.
Map<String, int> mentionCounts(
  Iterable<SearchSource> entries,
  Map<String, List<String>> extracted,
) {
  final spelling = <String, String>{};
  final counts = <String, int>{};
  for (final s in entries) {
    final names = <String>{};
    final found = extracted[s.id] ?? const <String>[];
    final text = found.isEmpty ? '' : plainTextFromDelta(s.json).toLowerCase();
    for (final n in [
      ...s.people,
      for (final f in found)
        if (_whole(f.trim()).hasMatch(text)) f,
    ]) {
      final t = n.trim();
      if (t.isEmpty) continue;
      final key = t.toLowerCase();
      spelling.putIfAbsent(key, () => t);
      names.add(key);
    }
    for (final key in names) {
      counts[key] = (counts[key] ?? 0) + 1;
    }
  }
  return {for (final e in counts.entries) spelling[e.key]!: e.value};
}

RegExp _whole(String name) => RegExp(
  '(^|[^\\p{L}\\p{N}])${RegExp.escape(name.toLowerCase())}(\$|[^\\p{L}\\p{N}])',
  unicode: true,
);

/// The entries a persona's summary may read: ones that name them (in the
/// text or as tea people), never vault, waiting, deleted entries or clips.
List<JournalModel> personaEntries(Persona p, Iterable<JournalModel> entries) {
  final key = p.name.toLowerCase();
  final match = _whole(p.name);
  return [
    for (final e in entries)
      if (!e.isPrivate &&
          !e.isDeleted &&
          !e.isClip &&
          (e.people.any((n) => n.toLowerCase() == key) ||
              match.hasMatch(plainTextFromDelta(e.json).toLowerCase())))
        e,
  ];
}

/// The writer's people pages and the names Nib may ask about. Hive box
/// `personas_<uid>`: `rec:<id>` hold the synced [PeopleRecords]
/// (persona ids, and `never:<name>`), `notnow:<name>` the mention count
/// when the writer said Not now, `summary:<id>` this phone's summaries,
/// `names:<entryId>` the names found in an entry.
class PersonaStore {
  static PersonaStore? _instance;
  static PersonaStore get instance => _instance ??= PersonaStore();
  static set instance(PersonaStore s) => _instance = s;

  Box<dynamic>? _box;
  String? uid;

  /// Bumped on every change, for Obx.
  final version = 0.obs;

  /// Called after a change the writer made, to sync it.
  void Function()? onChanged;

  bool get isOpen => _box != null;

  Future<void> open(String uid) async {
    await close();
    _box = await Hive.openBox<dynamic>('personas_$uid');
    this.uid = uid;
    version.value++;
  }

  Future<void> close() async {
    final box = _box;
    _box = null;
    uid = null;
    await box?.close();
  }

  PeopleRecords get records {
    final box = _box;
    if (box == null) return {};
    return {
      for (final k in box.keys.cast<String>())
        if (k.startsWith('rec:'))
          k.substring(4): Map<String, Object?>.from(box.get(k) as Map),
    };
  }

  /// Takes merged records from sync.
  Future<void> writeRecords(PeopleRecords merged) async {
    final box = _box;
    if (box == null) return;
    await box.putAll({for (final e in merged.entries) 'rec:${e.key}': e.value});
    version.value++;
  }

  Future<void> _put(String key, Map<String, Object?> record) async {
    await _box?.put('rec:$key', record);
    version.value++;
    onChanged?.call();
  }

  int get _now => DateTime.now().toUtc().millisecondsSinceEpoch;

  Persona _persona(String id, Map<String, Object?> r) {
    final s = _box?.get('summary:$id') as Map?;
    return Persona(
      id: id,
      name: r['name'] as String? ?? '',
      notes: r['notes'] as String? ?? '',
      summary: s?['text'] as String?,
      entryIds: List<String>.from(s?['entries'] as List? ?? const []),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(r['u'] as int),
      deletedAt: r['deleted'] == true
          ? DateTime.fromMillisecondsSinceEpoch(r['u'] as int)
          : null,
    );
  }

  /// Every person with a page, by name.
  List<Persona> get all {
    final list = [
      for (final e in records.entries)
        if (!e.key.startsWith('never:') && e.value['deleted'] != true)
          _persona(e.key, e.value),
    ];
    return list
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  Persona? byId(String id) => all.where((p) => p.id == id).firstOrNull;

  /// The people [text] names, as whole words, ignoring case.
  List<Persona> mentionedIn(String text) {
    final lower = text.toLowerCase();
    return [
      for (final p in all)
        if (p.name.isNotEmpty && _whole(p.name).hasMatch(lower)) p,
    ];
  }

  /// The name to ask about next: written about in 3+ entries, without a
  /// page, never declined, and 5 more mentions since a Not now.
  String? nextToAsk(Map<String, int> counts) {
    final recs = records;
    final taken = {
      for (final e in recs.entries)
        if (!e.key.startsWith('never:'))
          (e.value['name'] as String? ?? '').toLowerCase(),
    };
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    for (final e in sorted) {
      if (e.value < 3) break;
      final key = e.key.toLowerCase();
      if (taken.contains(key) || recs.containsKey('never:$key')) continue;
      final asked = _box?.get('notnow:$key');
      if (asked is int && e.value < asked + 5) continue;
      return e.key;
    }
    return null;
  }

  Future<Persona> accept(String name) async {
    final id = 'p${DateTime.now().microsecondsSinceEpoch}';
    await _put(id, {'name': name.trim(), 'notes': '', 'u': _now});
    return byId(id)!;
  }

  Future<void> notNow(String name, {required int mentions}) async {
    await _box?.put('notnow:${name.toLowerCase()}', mentions);
    version.value++;
  }

  Future<void> never(String name) => _put('never:${name.toLowerCase()}', {
    'name': name,
    'u': _now,
    'never': true,
  });

  Future<void> rename(String id, String name) async {
    final r = records[id];
    if (r == null) return;
    await _put(id, {...r, 'name': name.trim(), 'u': _now});
  }

  Future<void> editNotes(String id, String notes) async {
    final r = records[id];
    if (r == null || r['deleted'] == true || r['notes'] == notes) return;
    await _put(id, {...r, 'notes': notes, 'u': _now});
  }

  /// Removes the page and never asks about that name again.
  Future<void> delete(String id) async {
    final r = records[id];
    if (r == null) return;
    await _put(id, {...r, 'notes': '', 'deleted': true, 'u': _now});
    await never(r['name'] as String? ?? '');
    await _box?.delete('summary:$id');
  }

  /// Names found in entry [entryId] when it was last saved at [updatedAt].
  ({List<String> names, int updatedAt})? namesIn(String entryId) {
    final r = _box?.get('names:$entryId') as Map?;
    if (r == null) return null;
    return (names: List<String>.from(r['n'] as List), updatedAt: r['u'] as int);
  }

  Future<void> setNamesIn(String entryId, List<String> names, int updatedAt) =>
      _box?.put('names:$entryId', {'n': names, 'u': updatedAt}) ??
      Future.value();

  Map<String, List<String>> get extracted {
    final box = _box;
    if (box == null) return {};
    return {
      for (final k in box.keys.cast<String>())
        if (k.startsWith('names:'))
          k.substring(6): List<String>.from((box.get(k) as Map)['n'] as List),
    };
  }

  /// Writes "What your journal says" for [id] from [entries] (non-vault
  /// entries naming them), with the chat model.
  Future<void> refreshSummary(
    String id, {
    required Iterable<JournalModel> entries,
    AiService? ai,
  }) async {
    final p = byId(id);
    if (p == null) return;
    final picked = personaEntries(p, entries).toList()
      ..sort((a, b) => b.timestamp!.compareTo(a.timestamp!));
    final recent = picked.take(8).toList();
    if (recent.isEmpty) return;
    final notes = recent
        .map((e) {
          final words = plainTextFromDelta(e.json).trim().split(RegExp(r'\s+'));
          return '- ${fitTokens(words.take(80).join(' '), 150)}';
        })
        .join('\n');
    final raw = StringBuffer();
    try {
      await for (final piece in (ai ?? AiService.instance).chat([
        const ChatMessage(
          'system',
          'You summarise what a journal says about one person. 2 to 3 short '
              'sentences, plain words, only facts from the notes, no advice, '
              'in the language of the notes. /no_think',
        ),
        ChatMessage('user', 'Person: ${p.name}\nJournal notes:\n$notes'),
      ], maxTokens: 160)) {
        raw.write(piece);
      }
    } catch (e) {
      debugPrint('Persona summary failed: $e');
      return;
    }
    final text = raw.toString().trim();
    if (text.isEmpty) return;
    await _box?.put('summary:$id', {
      'text': text,
      'entries': [for (final e in recent) e.id],
    });
    version.value++;
  }

  /// A persona's notes and summary as Nib context, for each one [message]
  /// names.
  Future<List<Excerpt>> excerptsFor(String message) async => [
    for (final p in mentionedIn(message))
      Excerpt(
        entryId: '',
        date: p.updatedAt,
        text: [
          'About ${p.name}',
          if (p.notes.trim().isNotEmpty)
            "the writer's notes: ${p.notes.trim()}",
          if (p.summary != null) 'from the journal: ${p.summary}',
        ].join('; '),
      ),
  ];
}

/// The names of people [text] mentions, from the chat model. Empty when
/// the model can't run or answers something else.
Future<List<String>> extractNames(String text, {AiService? ai}) async {
  final raw = StringBuffer();
  try {
    await for (final piece in (ai ?? AiService.instance).chat([
      const ChatMessage(
        'system',
        'List the names of the people mentioned in the text: real people the '
            'writer knows, not the writer, not famous people. Reply with a '
            'JSON list of the names only, exactly as written, or [] when '
            'the text names nobody. /no_think',
      ),
      ChatMessage('user', fitTokens(text, 3000)),
    ], maxTokens: 64)) {
      raw.write(piece);
    }
  } catch (_) {
    return const [];
  }
  final lower = text.toLowerCase();
  return [
    for (final n in parseNameList(raw.toString()))
      if (_whole(n).hasMatch(lower)) n,
  ];
}

/// The JSON list of names in [reply], or [] when there's none.
List<String> parseNameList(String reply) {
  final start = reply.indexOf('['), end = reply.lastIndexOf(']');
  if (start < 0 || end <= start) return const [];
  try {
    final list = jsonDecode(reply.substring(start, end + 1));
    if (list is! List) return const [];
    return [
      for (final n in list)
        if (n is String &&
            n.trim().length > 1 &&
            n.trim().length < 40 &&
            // * A sentence ("Thank you."), not a name.
            !RegExp(r'[.!?]$').hasMatch(n.trim()))
          n.trim(),
    ];
  } on FormatException {
    return const [];
  }
}

/// Looks for people's names in up to [max] entries saved since they were
/// last read. Only entries outside the vault.
Future<void> findNames({
  required Iterable<JournalModel> entries,
  required PersonaStore store,
  AiService? ai,
  int max = 5,
  bool Function()? keepGoing,
  DateTime Function()? now,
}) async {
  // * An entry saved in the last 10 minutes is probably still being
  // * written: leave it for later rather than run the chat model mid-typing.
  final settledBefore = (now ?? DateTime.now)().subtract(
    const Duration(minutes: 10),
  );
  var done = 0;
  for (final e in entries) {
    if (done >= max || !store.isOpen) return;
    if (keepGoing != null && !keepGoing()) return;
    if (e.id == null || e.isPrivate || e.isDeleted || e.isClip) continue;
    if (e.updatedAt.isAfter(settledBefore)) continue;
    final at = e.updatedAt.millisecondsSinceEpoch;
    if (store.namesIn(e.id!)?.updatedAt == at) continue;
    final text = plainTextFromDelta(e.json).trim();
    final names = text.isEmpty
        ? const <String>[]
        : await extractNames(text, ai: ai);
    await store.setNamesIn(e.id!, names, at);
    done++;
  }
  if (done > 0) store.version.value++;
}
