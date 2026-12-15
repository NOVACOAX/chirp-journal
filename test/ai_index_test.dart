import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/ai/ai_index.dart';
import 'package:chirp_journal/services/ai/ai_indexer.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_ai_backend.dart';
import 'support/journal_harness.dart';

JournalModel _entry(
  String id, {
  String text = 'Hello',
  List<String>? images,
  int privacy = 0,
  String? kind,
  DateTime? updated,
}) => JournalModel(
  id: id,
  timestamp: DateTime(2026, 1, 1),
  json: '[{"insert":"$text\\n"}]',
  images: images,
  privacyLevel: privacy,
  kind: kind,
)..updatedAt = updated ?? DateTime(2026, 1, 2);

void main() {
  final h = JournalHarness();
  late FakeAiBackend backend;
  late AiService ai;
  late AiIndex index;
  var entries = <JournalModel>[];
  var model = 'm1';
  final described = <String>[];

  AiIndexer indexer() => AiIndexer(
    ai: ai,
    index: index,
    entries: () => entries,
    modelId: () => model,
    ready: () async => true,
    describeMedia: (entry, name, {required video}) async {
      described.add(name);
      return const MediaCaption('a dog on a beach', ['dog', 'beach']);
    },
  );

  setUp(() async {
    await h.setUp();
    AiSettings.useMemoryStore();
    AiSettings.enabled = true;
    backend = FakeAiBackend();
    ai = AiService(
      backend: backend,
      modelPath: (id) async => '/m/$id',
      smallIdle: Duration.zero,
    );
    index = AiIndex();
    await index.open('u1');
    entries = [];
    model = 'm1';
    described.clear();
  });

  tearDown(() async {
    await index.close();
    await h.tearDown();
  });

  test('photo-only entry gets indexed by its caption', () async {
    entries = [
      _entry('a', text: '', images: ['p.jpg']),
    ];
    await indexer().runNow();
    expect(index.entries.single.entryId, 'a');
    expect(index.media.single.caption, 'a dog on a beach');
    expect(index.media.single.objects, ['dog', 'beach']);
    expect(backend.embedded.any((t) => t.contains('a dog on a beach')), isTrue);
  });

  test("unchanged entry isn't re-embedded", () async {
    entries = [
      _entry('a', images: ['p.jpg']),
    ];
    final i = indexer();
    await i.runNow();
    final count = backend.embedded.length;
    await i.runNow();
    expect(backend.embedded.length, count);
    expect(described, ['p.jpg']);
  });

  test('model id change re-embeds', () async {
    entries = [_entry('a')];
    final i = indexer();
    await i.runNow();
    final count = backend.embedded.length;
    model = 'm2';
    await i.runNow();
    expect(backend.embedded.length, greaterThan(count));
    expect(index.entries.single.modelId, 'm2');
  });

  test('deleted entries lose their vectors', () async {
    entries = [_entry('a'), _entry('b')];
    final i = indexer();
    await i.runNow();
    entries = [_entry('a')];
    await i.runNow();
    expect(index.entries.map((e) => e.entryId), ['a']);
  });

  test(
    'vault entry vectors go to the vault box only and vanish on dropVault',
    () async {
      entries = [_entry('v', text: 'secret', privacy: 2)];
      final i = indexer();
      await i.runNow();
      expect(index.entries, isEmpty);
      await index.openVault(List.filled(32, 7));
      await i.runNow();
      expect(index.entries.single.entryId, 'v');
      expect(index.mainEntryIds, isEmpty);
      index.dropVault();
      expect(index.entries, isEmpty);
      await index.openVault(List.filled(32, 7));
      expect(index.entries.single.entryId, 'v');
    },
  );

  test('waiting entries and clips are skipped', () async {
    entries = [
      _entry('w', privacy: 1),
      _entry('c', kind: 'clip'),
      _entry('ok'),
    ];
    await indexer().runNow();
    expect(index.entries.map((e) => e.entryId), ['ok']);
  });

  test('2,000 entries index in batches of 10', () async {
    entries = [for (var n = 0; n < 2000; n++) _entry('e$n', text: 'entry $n')];
    final i = indexer();
    final run = i.runNow();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await i.pause();
    final paused = backend.embedded.length;
    expect(paused % 10, 0);
    expect(paused, lessThan(2000));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(backend.embedded.length, paused);
    i.resume();
    await run;
    expect(backend.embedded.length, 2000);
    expect(index.entries.length, 2000);
  });

  test('stop ends a run at once and nothing more is written', () async {
    entries = [for (var n = 0; n < 500; n++) _entry('e$n', text: 'entry $n')];
    var after = 0;
    final i = AiIndexer(
      ai: ai,
      index: index,
      entries: () => entries,
      modelId: () => model,
      ready: () async => true,
      describeMedia: (entry, name, {required video}) async => null,
      afterPass: () async => after++,
    );
    final run = i.runNow();
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await i.stop();
    final stoppedAt = backend.embedded.length;
    expect(stoppedAt, lessThan(500));
    await run;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(backend.embedded.length, stoppedAt);
    expect(after, 0);
    // * A later run (the next sign-in) works again.
    entries = [_entry('x')];
    await i.runNow();
    expect(index.entries.map((v) => v.entryId), contains('x'));
  });
}
