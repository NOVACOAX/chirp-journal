import 'dart:convert';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:flutter_test/flutter_test.dart';

String delta(String text) => jsonEncode([
  {'insert': text},
  {
    'insert': {'image': 'a.jpg'},
  },
  {'insert': '\n'},
]);

SearchDocument doc(
  String id,
  String text, {
  List<String> labels = const [],
  String? address,
  DateTime? timestamp,
  List<String> images = const [],
  List<String> videos = const [],
  bool favorite = false,
  bool pinned = false,
  int? mood,
  List<String> feelings = const [],
  String? kind,
  List<String> people = const [],
}) => SearchDocument.fromSource(
  SearchSource.fromEntry(
    JournalModel(
      id: id,
      json: delta(text),
      labels: labels,
      address: address,
      timestamp: timestamp ?? DateTime(2024, 1, 1),
      images: images,
      videos: videos,
      favorite: favorite,
      pinned: pinned,
      mood: mood,
      feelings: feelings,
      kind: kind,
      people: people,
    ),
  ),
);

void main() {
  group('plainTextFromDelta', () {
    test('keeps text and skips embeds', () {
      expect(plainTextFromDelta(delta('Hello')), 'Hello\n');
    });

    test('returns empty for null or malformed JSON', () {
      expect(plainTextFromDelta(null), '');
      expect(plainTextFromDelta('not json'), '');
      expect(plainTextFromDelta('{"a":1}'), '');
    });
  });

  test('buildSearchIndexInBackground runs in an isolate', () async {
    final docs = await buildSearchIndexInBackground([
      SearchSource.fromEntry(JournalModel(id: 'a', json: delta('Beach day'))),
    ]);
    expect(docs.single.textLower, contains('beach day'));
  });

  group('searchDocuments', () {
    final docs = [
      doc(
        'beach',
        'We swam at the Beach until sunset.',
        timestamp: DateTime(2024, 6, 1),
        images: ['a.jpg'],
      ),
      doc(
        'work',
        'Long day at work.',
        labels: ['Office'],
        timestamp: DateTime(2024, 6, 2),
        favorite: true,
      ),
      doc(
        'trip',
        'Train ride.',
        address: 'Mombasa Beach Road',
        timestamp: DateTime(2024, 5, 1),
        videos: ['v.mp4'],
        pinned: true,
      ),
    ];

    test('matches text case-insensitively', () {
      final hits = searchDocuments(docs, 'BEACH', const SearchFilters());
      expect(hits.map((h) => h.document.id), ['beach', 'trip']);
    });

    test('every term must match', () {
      expect(
        searchDocuments(
          docs,
          'beach sunset',
          const SearchFilters(),
        ).map((h) => h.document.id),
        ['beach'],
      );
    });

    test('matches labels and address', () {
      final label = searchDocuments(docs, 'office', const SearchFilters());
      expect(label.single.document.id, 'work');
      expect(label.single.matchedLabels, ['Office']);

      final place = searchDocuments(docs, 'mombasa', const SearchFilters());
      expect(place.single.document.id, 'trip');
      expect(place.single.matchedAddress, isTrue);
    });

    test('highlights matches in the snippet', () {
      final hit = searchDocuments(docs, 'beach', const SearchFilters()).first;
      final (start, end) = hit.highlights.single;
      expect(hit.snippet.substring(start, end), 'Beach');
    });

    test('merges overlapping highlights', () {
      final hit = searchDocuments(
        [doc('x', 'sunset')],
        'sun sunset',
        const SearchFilters(),
      ).single;
      expect(hit.highlights, [(0, 6)]);
    });

    test('long text gets a snippet around the first match', () {
      final long = '${'word ' * 100}needle${' tail' * 100}';
      final hit = searchDocuments(
        [doc('x', long)],
        'needle',
        const SearchFilters(),
      ).single;
      expect(hit.snippet.startsWith('…'), isTrue);
      expect(hit.snippet.endsWith('…'), isTrue);
      final (start, end) = hit.highlights.single;
      expect(hit.snippet.substring(start, end), 'needle');
    });

    test('no query and no filters gives no results', () {
      expect(searchDocuments(docs, '  ', const SearchFilters()), isEmpty);
    });

    test('filters work without a query', () {
      expect(
        searchDocuments(
          docs,
          '',
          const SearchFilters(hasPhoto: true),
        ).map((h) => h.document.id),
        ['beach'],
      );
      expect(
        searchDocuments(
          docs,
          '',
          const SearchFilters(hasVideo: true),
        ).map((h) => h.document.id),
        ['trip'],
      );
      expect(
        searchDocuments(
          docs,
          '',
          const SearchFilters(favorite: true),
        ).map((h) => h.document.id),
        ['work'],
      );
      expect(
        searchDocuments(
          docs,
          '',
          const SearchFilters(pinned: true),
        ).map((h) => h.document.id),
        ['trip'],
      );
    });

    test('date range includes both end days', () {
      final hits = searchDocuments(
        docs,
        '',
        SearchFilters(from: DateTime(2024, 6, 1), to: DateTime(2024, 6, 1)),
      );
      expect(hits.map((h) => h.document.id), ['beach']);
    });

    test('results are newest first', () {
      final hits = searchDocuments(docs, 'a', const SearchFilters());
      expect(hits.map((h) => h.document.id), ['work', 'beach', 'trip']);
    });
  });

  group('mood filters', () {
    final docs = [
      doc('great', 'Sunny walk.', mood: 5, feelings: ['happy', 'calm']),
      doc('good', 'Quiet evening.', mood: 4, feelings: ['calm']),
      doc('okay', 'Regular day.', mood: 3, feelings: ['tired']),
      doc('none', 'No mood here.'),
      doc('anxious', 'Busy day.', mood: 2, feelings: ['anxious']),
    ];

    List<String> ids(SearchFilters filters, [String query = '']) =>
        searchDocuments(docs, query, filters).map((h) => h.document.id).toList()
          ..sort();

    test('filters by mood score', () {
      expect(ids(const SearchFilters(moods: {4, 5})), ['good', 'great']);
    });

    test('filters by any of the feelings', () {
      expect(ids(const SearchFilters(feelings: {'calm', 'tired'})), [
        'good',
        'great',
        'okay',
      ]);
    });

    test('mood and feeling filters combine with AND', () {
      expect(
        ids(const SearchFilters(moods: {4}, feelings: {'calm', 'happy'})),
        ['good'],
      );
      expect(ids(const SearchFilters(moods: {3}, feelings: {'calm'})), isEmpty);
    });

    test('isEmpty is false with only a mood filter', () {
      expect(const SearchFilters().isEmpty, isTrue);
      expect(const SearchFilters(moods: {1}).isEmpty, isFalse);
      expect(const SearchFilters(feelings: {'calm'}).isEmpty, isFalse);
    });

    test('copyWith sets and keeps mood filters', () {
      final f = const SearchFilters().copyWith(moods: {2}, feelings: {'sad'});
      expect(f.moods, {2});
      expect(f.feelings, {'sad'});
      final kept = f.copyWith(hasPhoto: true);
      expect(kept.moods, {2});
      expect(kept.feelings, {'sad'});
    });

    test("feeling names in the query text don't match by themselves", () {
      expect(ids(const SearchFilters(), 'anxious'), isEmpty);
    });
  });

  group('kind and people filters', () {
    final docs = [
      doc('plain', 'Went to the shop.'),
      doc('rant', 'So annoyed today.', kind: 'rant'),
      doc('tea', 'Spilled the tea.', kind: 'tea', people: ['Sam', 'Ana']),
      doc('tea2', 'More tea.', kind: 'tea', people: ['Lee']),
    ];

    List<String> ids(SearchFilters filters) =>
        [for (final hit in searchDocuments(docs, '', filters)) hit.document.id]
          ..sort();

    test('kinds keeps only entries of that kind', () {
      expect(ids(const SearchFilters(kinds: {'tea'})), ['tea', 'tea2']);
      expect(ids(const SearchFilters(kinds: {'rant'})), ['rant']);
      expect(ids(const SearchFilters(kinds: {'rant', 'tea'})), [
        'rant',
        'tea',
        'tea2',
      ]);
    });

    test('people matches an entry with any of the names', () {
      expect(ids(const SearchFilters(people: {'Sam'})), ['tea']);
      expect(ids(const SearchFilters(people: {'Ana', 'Lee'})), ['tea', 'tea2']);
    });

    test('people matches names however they were capitalised', () {
      expect(ids(const SearchFilters(people: {'sam'})), ['tea']);
      expect(ids(const SearchFilters(people: {'LEE'})), ['tea2']);
    });

    test('the people sheet lists each name once, sorted', () {
      expect(peopleChoices(['sam', 'Ana', 'Sam', 'lee', 'SAM']), [
        'Ana',
        'lee',
        'sam',
      ]);
      expect(hasPerson({'sam'}, 'Sam'), isTrue);
      expect(hasPerson({'Ana'}, 'Sam'), isFalse);
    });

    test('the new filters count as filters and copy', () {
      expect(const SearchFilters(kinds: {'tea'}).isEmpty, isFalse);
      expect(const SearchFilters(people: {'Sam'}).isEmpty, isFalse);
      final copy = const SearchFilters(
        kinds: {'tea'},
        people: {'Sam'},
      ).copyWith(hasPhoto: true);
      expect(copy.kinds, {'tea'});
      expect(copy.people, {'Sam'});
    });
  });
}
