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
}
