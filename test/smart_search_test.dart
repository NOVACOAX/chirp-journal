import 'dart:typed_data';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/ai/ai_index.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/smart_search.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'support/fake_ai_backend.dart';
import 'support/journal_harness.dart';

/// Three topics: sea, money, other. Texts about the sea point the same way.
Float32List _vec(String text) {
  final t = text.toLowerCase();
  if (RegExp('beach|sea|swam|coast|diani').hasMatch(t)) {
    return Float32List.fromList([1, 0, 0]);
  }
  if (RegExp('tax|bill').hasMatch(t)) return Float32List.fromList([0, 1, 0]);
  return Float32List.fromList([0, 0, 1]);
}

JournalModel _entry(String id, {String? address, List<String>? images}) =>
    JournalModel(
      id: id,
      timestamp: DateTime(2026, 1, 1),
      json: '[{"insert":"x\\n"}]',
      address: address,
      images: images,
    );

void main() {
  final h = JournalHarness();
  late FakeAiBackend backend;
  late AiService ai;
  late AiIndex index;
  var entries = <JournalModel>[];

  Future<List<SmartHit>> search(
    String q, {
    Set<String> words = const {},
    Set<String>? visible,
  }) => smartSearch(
    q,
    wordHitIds: words,
    visibleIds: visible ?? {for (final e in entries) e.id!},
    ai: ai,
    index: index,
    entries: () => entries,
  );

  Future<void> vectors(String id, String text, {bool vault = false}) =>
      index.putEntry(
        EntryVectors(
          entryId: id,
          updatedAt: DateTime(2026),
          modelId: 'm',
          chunks: [_vec(text)],
        ),
        vault: vault,
      );

  setUp(() async {
    await h.setUp();
    Get.testMode = true;
    AiSettings.useMemoryStore();
    AiSettings.enabled = true;
    backend = FakeAiBackend()..vectors = _vec;
    ai = AiService(
      backend: backend,
      modelPath: (id) async => '/m/$id',
      smallIdle: Duration.zero,
    );
    index = AiIndex();
    await index.open('u1');
    entries = [];
    clearPlaceVectors();
  });

  tearDown(() async {
    await index.close();
    await h.tearDown();
  });

  test('"day at the beach" finds "swam in the sea" by meaning', () async {
    entries = [_entry('sea'), _entry('tax')];
    await vectors('sea', 'swam in the sea');
    await vectors('tax', 'paid my tax bill');
    final hits = await search('day at the beach');
    expect(hits.map((h) => h.entryId), ['sea']);
    expect(hits.single.reason, MatchReason.meaning);
    expect(backend.embedded.last, 'query: day at the beach');
  });

  test('finds a photo-only entry by photo with detail "beach"', () async {
    entries = [
      _entry('p', images: ['p.jpg']),
    ];
    await vectors('p', 'other');
    await index.putMedia(
      MediaLabels(
        fileName: 'p.jpg',
        caption: 'people on a sunny beach',
        objects: const ['beach'],
        vector: _vec('beach'),
      ),
      vault: false,
    );
    final hits = await search('seaside');
    expect(hits.single.entryId, 'p');
    expect(hits.single.reason, MatchReason.photo);
    expect(hits.single.detail, 'beach');
    expect(reasonText(hits.single), 'Photo: beach');
  });

  test('place named "Diani Beach" matches by place', () async {
    entries = [_entry('d', address: 'Diani Beach')];
    await vectors('d', 'other');
    final hits = await search('the coast');
    expect(hits.single.reason, MatchReason.place);
    expect(reasonText(hits.single), 'Place: Diani Beach');
  });

  test("word hits stay first and aren't repeated", () async {
    entries = [_entry('a'), _entry('b')];
    await vectors('a', 'beach');
    await vectors('b', 'sea');
    final hits = await search('beach', words: {'a'});
    expect(hits.map((h) => h.entryId), ['b']);
  });

  test('hidden vault entries never appear', () async {
    await index.openVault(List.filled(32, 1));
    entries = [_entry('v')];
    await vectors('v', 'sea', vault: true);
    final hits = await search('beach', visible: {});
    expect(hits, isEmpty);
  });

  test('AI off → smartSearch returns []', () async {
    entries = [_entry('sea')];
    await vectors('sea', 'sea');
    AiSettings.enabled = false;
    expect(await search('beach'), isEmpty);
  });

  testWidgets('Search by meaning chip shows when Light isn\'t ready', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SmartSearchResults(
            query: 'beach',
            wordHitIds: const {},
            onOpen: (_) {},
            ready: () async => false,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Search by meaning'), findsOneWidget);
  });
}
