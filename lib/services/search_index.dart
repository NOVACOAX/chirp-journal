import 'dart:convert';
import 'dart:isolate';

import 'package:chirp_journal/models/journal_model.dart';

/// What the index needs from one entry. Plain data, so it can be sent to an
/// isolate (a `JournalModel` holds a reference to its Hive box).
class SearchSource {
  const SearchSource({
    required this.id,
    required this.json,
    required this.labels,
    required this.address,
    required this.timestamp,
    required this.hasPhoto,
    required this.hasVideo,
    required this.hasAudio,
    required this.favorite,
    required this.pinned,
    this.mood,
    this.feelings = const [],
    this.kind,
    this.people = const [],
    this.inVault = false,
  });

  factory SearchSource.fromEntry(JournalModel entry) => SearchSource(
    id: entry.id ?? '',
    json: entry.json,
    labels: List<String>.of(entry.labels ?? const []),
    address: entry.address,
    timestamp: entry.timestamp,
    hasPhoto: entry.images?.isNotEmpty ?? false,
    hasVideo: entry.videos?.isNotEmpty ?? false,
    hasAudio: entry.audio?.isNotEmpty ?? false,
    favorite: entry.favorite,
    pinned: entry.pinned,
    mood: entry.mood,
    feelings: List<String>.of(entry.feelings),
    kind: entry.kind,
    people: List<String>.of(entry.people),
    inVault: entry.inVault,
  );

  final String id;
  final String? json;
  final List<String> labels;
  final String? address;
  final DateTime? timestamp;
  final bool hasPhoto;
  final bool hasVideo;
  final bool hasAudio;
  final bool favorite;
  final bool pinned;

  /// 1 (awful) to 5 (great), or null when none was picked.
  final int? mood;

  /// Ids of the picked feelings.
  final List<String> feelings;

  /// `'rant'`, `'tea'`, or null for a normal entry.
  final String? kind;

  /// Names in a tea or rant entry.
  final List<String> people;

  /// An opened vault entry (only in the index while the vault is open).
  final bool inVault;
}

/// One entry in the search index, with lower-cased copies for matching.
class SearchDocument {
  SearchDocument._({
    required this.source,
    required this.text,
    required this.textLower,
    required this.labelsLower,
    required this.addressLower,
  });

  factory SearchDocument.fromSource(SearchSource source) {
    // * Whitespace becomes plain spaces so snippets stay on one line. This
    // * keeps the length, so match offsets still line up.
    final text = plainTextFromDelta(source.json).replaceAll(RegExp(r'\s'), ' ');
    return SearchDocument._(
      source: source,
      text: text,
      textLower: text.toLowerCase(),
      labelsLower: [for (final label in source.labels) label.toLowerCase()],
      addressLower: source.address?.toLowerCase() ?? '',
    );
  }

  final SearchSource source;
  final String text;
  final String textLower;
  final List<String> labelsLower;
  final String addressLower;

  String get id => source.id;
}

/// Flattens a Quill delta JSON string to its text. Embeds (images, videos)
/// are skipped. Returns an empty string for missing or malformed JSON.
String plainTextFromDelta(String? json) {
  if (json == null || json.isEmpty) return '';
  try {
    final ops = jsonDecode(json);
    if (ops is! List) return '';
    final buffer = StringBuffer();
    for (final op in ops) {
      if (op is Map && op['insert'] is String) buffer.write(op['insert']);
    }
    return buffer.toString();
  } on FormatException {
    return '';
  }
}

List<SearchDocument> buildSearchDocuments(List<SearchSource> sources) => [
  for (final source in sources)
    if (source.id.isNotEmpty) SearchDocument.fromSource(source),
];

/// Builds the index in a background isolate so typing stays smooth.
/// Top-level on purpose: a closure inside a method can capture `this`,
/// which isolates can't receive.
Future<List<SearchDocument>> buildSearchIndexInBackground(
  List<SearchSource> sources,
) => Isolate.run(() => buildSearchDocuments(sources));

/// Filters applied on top of the search text.
class SearchFilters {
  const SearchFilters({
    this.from,
    this.to,
    this.hasPhoto = false,
    this.hasVideo = false,
    this.hasAudio = false,
    this.favorite = false,
    this.pinned = false,
    this.moods = const {},
    this.feelings = const {},
    this.kinds = const {},
    this.people = const {},
    this.vaultOnly = false,
  });

  /// First day included.
  final DateTime? from;

  /// Last day included (the whole day).
  final DateTime? to;
  final bool hasPhoto;
  final bool hasVideo;
  final bool hasAudio;
  final bool favorite;
  final bool pinned;

  /// Mood scores to keep. Empty means any.
  final Set<int> moods;

  /// Feeling ids to keep: an entry needs at least one. Empty means any.
  final Set<String> feelings;

  /// Entry kinds to keep (`'rant'`, `'tea'`). Empty means any.
  final Set<String> kinds;

  /// Names to keep: an entry needs at least one. Empty means any.
  final Set<String> people;

  /// Only vault entries (the Vault filter, shown while the vault is open).
  final bool vaultOnly;

  bool get isEmpty =>
      from == null &&
      to == null &&
      !hasPhoto &&
      !hasVideo &&
      !hasAudio &&
      !favorite &&
      !pinned &&
      moods.isEmpty &&
      feelings.isEmpty &&
      kinds.isEmpty &&
      people.isEmpty &&
      !vaultOnly;

  SearchFilters copyWith({
    DateTime? Function()? from,
    DateTime? Function()? to,
    bool? hasPhoto,
    bool? hasVideo,
    bool? hasAudio,
    bool? favorite,
    bool? pinned,
    Set<int>? moods,
    Set<String>? feelings,
    Set<String>? kinds,
    Set<String>? people,
    bool? vaultOnly,
  }) => SearchFilters(
    from: from != null ? from() : this.from,
    to: to != null ? to() : this.to,
    hasPhoto: hasPhoto ?? this.hasPhoto,
    hasVideo: hasVideo ?? this.hasVideo,
    hasAudio: hasAudio ?? this.hasAudio,
    favorite: favorite ?? this.favorite,
    pinned: pinned ?? this.pinned,
    moods: moods ?? this.moods,
    feelings: feelings ?? this.feelings,
    kinds: kinds ?? this.kinds,
    people: people ?? this.people,
    vaultOnly: vaultOnly ?? this.vaultOnly,
  );

  bool matches(SearchSource entry) {
    if (hasPhoto && !entry.hasPhoto) return false;
    if (hasVideo && !entry.hasVideo) return false;
    if (hasAudio && !entry.hasAudio) return false;
    if (favorite && !entry.favorite) return false;
    if (pinned && !entry.pinned) return false;
    if (vaultOnly && !entry.inVault) return false;
    if (moods.isNotEmpty && !moods.contains(entry.mood)) return false;
    if (feelings.isNotEmpty && !entry.feelings.any(feelings.contains)) {
      return false;
    }
    if (kinds.isNotEmpty && !kinds.contains(entry.kind)) return false;
    if (people.isNotEmpty) {
      // * Names are matched however they were capitalised.
      final wanted = {for (final name in people) name.toLowerCase()};
      if (!entry.people.any((name) => wanted.contains(name.toLowerCase()))) {
        return false;
      }
    }
    if (from != null || to != null) {
      final time = entry.timestamp;
      if (time == null) return false;
      if (from != null &&
          time.isBefore(DateTime(from!.year, from!.month, from!.day))) {
        return false;
      }
      if (to != null &&
          !time.isBefore(DateTime(to!.year, to!.month, to!.day + 1))) {
        return false;
      }
    }
    return true;
  }
}

/// [names] once each, however they were capitalised (the first spelling
/// seen wins), sorted without regard to case. For the people filter sheet.
List<String> peopleChoices(Iterable<String> names) {
  final byKey = <String, String>{};
  for (final name in names) {
    byKey.putIfAbsent(name.toLowerCase(), () => name);
  }
  return byKey.values.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

/// Whether [chosen] holds [name], however either was capitalised.
bool hasPerson(Iterable<String> chosen, String name) {
  final key = name.toLowerCase();
  return chosen.any((p) => p.toLowerCase() == key);
}

/// One search result: the entry, a snippet of its text, and the ranges in
/// the snippet to highlight.
class SearchHit {
  SearchHit({
    required this.document,
    required this.snippet,
    required this.highlights,
    required this.matchedLabels,
    required this.matchedAddress,
  });

  final SearchDocument document;
  final String snippet;

  /// Non-overlapping `(start, end)` ranges in [snippet], in order.
  final List<(int, int)> highlights;

  /// Labels that contain a search term.
  final List<String> matchedLabels;

  /// Whether a search term was found in the address.
  final bool matchedAddress;
}

/// Splits [query] into lower-case terms. Every term must match somewhere in
/// an entry: its text, a label or its address.
List<String> searchTerms(String query) => query
    .toLowerCase()
    .split(RegExp(r'\s+'))
    .where((term) => term.isNotEmpty)
    .toList();

/// Searches [documents] for [query] with [filters], newest first. With no
/// terms and no filters there are no results.
List<SearchHit> searchDocuments(
  Iterable<SearchDocument> documents,
  String query,
  SearchFilters filters, {
  int snippetLength = 140,
}) {
  final terms = searchTerms(query);
  if (terms.isEmpty && filters.isEmpty) return [];

  final hits = <SearchHit>[];
  for (final doc in documents) {
    if (!filters.matches(doc.source)) continue;
    final allMatch = terms.every(
      (term) =>
          doc.textLower.contains(term) ||
          doc.addressLower.contains(term) ||
          doc.labelsLower.any((label) => label.contains(term)),
    );
    if (!allMatch) continue;
    hits.add(_hit(doc, terms, snippetLength));
  }
  hits.sort((a, b) {
    final at = a.document.source.timestamp;
    final bt = b.document.source.timestamp;
    if (at == null && bt == null) return 0;
    if (at == null) return 1;
    if (bt == null) return -1;
    return bt.compareTo(at);
  });
  return hits;
}

SearchHit _hit(SearchDocument doc, List<String> terms, int snippetLength) {
  final text = doc.text;
  // * Lower-casing can change the length of some characters (e.g. 'İ').
  // * Highlight offsets are only valid when it doesn't.
  final alignable = doc.textLower.length == text.length;

  var first = -1;
  for (final term in terms) {
    final index = doc.textLower.indexOf(term);
    if (index >= 0 && (first < 0 || index < first)) first = index;
  }

  var start = 0;
  if (first > 0 && alignable) {
    start = (first - snippetLength ~/ 4).clamp(0, text.length);
    // * Start at a word boundary when one is close.
    final space = text.indexOf(' ', start);
    if (start > 0 && space >= 0 && space < first) start = space + 1;
  }
  final end = (start + snippetLength).clamp(0, text.length);
  final prefix = start > 0 ? '…' : '';
  final suffix = end < text.length ? '…' : '';
  final body = text.substring(start, end);
  final snippet = '$prefix$body$suffix';

  final highlights = <(int, int)>[];
  if (alignable) {
    final bodyLower = doc.textLower.substring(start, end);
    final ranges = <(int, int)>[];
    for (final term in terms) {
      var index = bodyLower.indexOf(term);
      while (index >= 0) {
        ranges.add((
          index + prefix.length,
          index + prefix.length + term.length,
        ));
        index = bodyLower.indexOf(term, index + term.length);
      }
    }
    ranges.sort((a, b) => a.$1.compareTo(b.$1));
    for (final range in ranges) {
      if (highlights.isNotEmpty && range.$1 <= highlights.last.$2) {
        final last = highlights.removeLast();
        highlights.add((last.$1, range.$2 > last.$2 ? range.$2 : last.$2));
      } else {
        highlights.add(range);
      }
    }
  }

  return SearchHit(
    document: doc,
    snippet: snippet,
    highlights: highlights,
    matchedLabels: [
      for (var i = 0; i < doc.labelsLower.length; i++)
        if (terms.any((term) => doc.labelsLower[i].contains(term)))
          doc.source.labels[i],
    ],
    matchedAddress: terms.any((term) => doc.addressLower.contains(term)),
  );
}
