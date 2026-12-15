import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/personas.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_ai_backend.dart';
import 'support/journal_harness.dart';

JournalModel _e(
  String id,
  String text, {
  List<String> people = const [],
  int privacy = 0,
}) => JournalModel(
  id: id,
  timestamp: DateTime(2026, 1, 1),
  json: '[{"insert":"$text\\n"}]',
  privacyLevel: privacy,
)..people = people;

void main() {
  final h = JournalHarness();
  late PersonaStore store;

  setUp(() async {
    await h.setUp();
    store = PersonaStore();
    await store.open('u1');
  });

  tearDown(() async {
    await store.close();
    await h.tearDown();
  });

  test('mentionCounts adds tea people and extracted names', () {
    final counts = mentionCounts(
      [
        SearchSource.fromEntry(_e('a', 'x', people: ['Sam'])),
        SearchSource.fromEntry(_e('b', 'Lunch with sam and Alex')),
        SearchSource.fromEntry(_e('c', 'x', people: ['sam'])),
      ],
      {
        'b': ['Sam', 'Alex'],
        'c': ['Sam'],
      },
    );
    expect(counts, {'Sam': 3, 'Alex': 1});
  });

  test('names the model made up never count', () async {
    final counts = mentionCounts(
      [
        SearchSource.fromEntry(_e('a', 'Coffee with Sarah')),
        SearchSource.fromEntry(_e('b', 'Laundry and leftovers')),
        SearchSource.fromEntry(_e('c', 'A samba class')),
      ],
      {
        'a': ['Sarah'],
        'b': ['Sarah', 'Sam'],
        'c': ['Sam'],
      },
    );
    expect(counts, {'Sarah': 1});

    AiSettings.useMemoryStore();
    AiSettings.enabled = true;
    final ai = AiService(
      backend: FakeAiBackend()..tokens = ['["Sam", "Alex", "Thank you."]'],
      modelPath: (id) async => '/m/$id',
    );
    expect(await extractNames('Thank you. Lunch with Alex', ai: ai), ['Alex']);
    expect(await extractNames('Deadline day', ai: ai), isEmpty);
  });

  test('asks only after 3 mentions', () {
    expect(store.nextToAsk({'Sam': 2}), isNull);
    expect(store.nextToAsk({'Sam': 3, 'Alex': 4}), 'Alex');
  });

  test('not now waits for 5 more', () async {
    await store.notNow('Sam', mentions: 3);
    expect(store.nextToAsk({'Sam': 7}), isNull);
    expect(store.nextToAsk({'Sam': 8}), 'Sam');
  });

  test('never and delete stop asking', () async {
    await store.never('Sam');
    expect(store.nextToAsk({'Sam': 30}), isNull);
    final alex = await store.accept('Alex');
    expect(store.nextToAsk({'Alex': 30}), isNull);
    await store.delete(alex.id);
    expect(store.all, isEmpty);
    expect(store.nextToAsk({'Alex': 30}), isNull);
  });

  test('rename and notes are kept', () async {
    final p = await store.accept('Sam');
    await store.rename(p.id, 'Samantha');
    await store.editNotes(p.id, 'My sister');
    final again = PersonaStore();
    await store.close();
    await again.open('u1');
    expect(again.all.single.name, 'Samantha');
    expect(again.all.single.notes, 'My sister');
    store = again;
  });

  test('mentionedIn matches whole names case-insensitively', () async {
    await store.accept('Sam');
    await store.accept('Jo');
    expect(store.mentionedIn('saw SAM today').map((p) => p.name), ['Sam']);
    expect(store.mentionedIn('Samuel and Joanna'), isEmpty);
    expect(store.mentionedIn('jo, sam!').length, 2);
  });

  test('summary ignores vault entries', () async {
    final p = await store.accept('Sam');
    final picked = personaEntries(p, [
      _e('a', 'lunch with Sam'),
      _e('v', 'Sam secret', privacy: 2),
      _e('w', 'Sam waiting', privacy: 1),
      _e('t', 'tea', people: ['Sam']),
      _e('n', 'nobody'),
    ]);
    expect(picked.map((e) => e.id), ['a', 't']);
  });

  test(
    "findNames leaves entries alone while they're still being written",
    () async {
      AiSettings.useMemoryStore();
      AiSettings.enabled = true;
      final backend = FakeAiBackend()..tokens = ['["Sam"]'];
      final ai = AiService(
        backend: backend,
        modelPath: (id) async => '/m/$id',
        chatIdle: Duration.zero,
        smallIdle: Duration.zero,
      );
      final now = DateTime(2026, 6, 1, 12);
      final fresh = _e('fresh', 'Saw Sam')
        ..updatedAt = now.subtract(const Duration(minutes: 1));
      final settled = _e('settled', 'Saw Sam')
        ..updatedAt = now.subtract(const Duration(hours: 1));
      await findNames(
        entries: [fresh, settled],
        store: store,
        ai: ai,
        now: () => now,
      );
      expect(store.namesIn('fresh'), isNull);
      expect(store.namesIn('settled')?.names, ['Sam']);
      await ai.shutDown();
    },
  );

  test('notes saved after a delete stay deleted', () async {
    final p = await store.accept('Sam');
    await store.editNotes(p.id, 'private thoughts');
    await store.delete(p.id);
    // * The page saves its notes as it closes, after the delete.
    await store.editNotes(p.id, 'private thoughts');
    expect(store.records[p.id]?['notes'], '');
    expect(store.records[p.id]?['deleted'], isTrue);
  });
}
