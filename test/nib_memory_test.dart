import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/nib/nib_chat_controller.dart';
import 'package:chirp_journal/services/ai/ai_index.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/chat_context.dart';
import 'package:chirp_journal/services/ai/nib_memory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'support/fake_ai_backend.dart';
import 'support/journal_harness.dart';

Float32List _vec(String text) => RegExp('beach|sea').hasMatch(text)
    ? Float32List.fromList([1, 0])
    : Float32List.fromList([0, 1]);

void main() {
  final h = JournalHarness();
  late FakeAiBackend backend;
  late AiService ai;
  late AiIndex index;
  final entries = <String, JournalModel>{};

  Future<void> add(String id, String text, {bool vault = false}) async {
    entries[id] = JournalModel(
      id: id,
      timestamp: DateTime(2026, 3, 3),
      json: '[{"insert":"$text\\n"}]',
      privacyLevel: vault ? 2 : 0,
    );
    await index.putEntry(
      EntryVectors(
        entryId: id,
        updatedAt: DateTime(2026),
        modelId: 'm',
        chunks: [_vec(text)],
      ),
      vault: vault,
    );
  }

  Future<List<Excerpt>> remember(String message) => recall(
    message,
    ai: ai,
    index: index,
    lookup: (id) => entries[id],
    visibleIds: entries.keys.toSet(),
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
    entries.clear();
  });

  tearDown(() async {
    await index.close();
    await h.tearDown();
  });

  test('recall returns at most 3 excerpts above the threshold', () async {
    for (var n = 0; n < 5; n++) {
      await add('s$n', 'swam in the sea $n');
    }
    await add('t', 'paid my tax');
    final got = await remember('I miss the beach');
    expect(got.length, 3);
    expect(got.every((e) => e.entryId.startsWith('s')), isTrue);
    expect(got.first.text, startsWith('swam in the sea'));
    expect(got.first.date, DateTime(2026, 3, 3));
  });

  test('excerpts are at most 120 words', () async {
    await add('long', 'sea ${List.filled(300, 'word').join(' ')}');
    final got = await remember('beach');
    expect(got.single.text.split(' ').length, lessThanOrEqualTo(121));
  });

  test('nibReadsJournal off → no excerpts', () async {
    await add('s', 'sea');
    AiSettings.nibReadsJournal = false;
    expect(await remember('beach'), isEmpty);
  });

  test('locking drops vault excerpts and chips', () async {
    await index.openVault(List.filled(32, 3));
    await add('v', 'sea secret', vault: true);
    expect((await remember('beach')).single.inVault, isTrue);

    final locked = StreamController<void>.broadcast();
    backend.tokens = ['[happy] Like that day [1].'];
    final c = NibChatController(
      ai: ai,
      random: Random(1),
      recall: remember,
      vaultLocked: locked.stream,
    );
    await c.send('the beach again');
    expect(c.turns.last.citedEntryIds, ['v']);

    index.dropVault();
    locked.add(null);
    await Future<void>.delayed(Duration.zero);
    expect(c.turns.last.citedEntryIds, isEmpty);
    // * The reply came from a vault entry: hidden, and left out of what
    // * Nib reads next.
    expect(c.turns.last.text, vaultHiddenText);
    expect(c.turns.last.hidden, isTrue);
    expect(await remember('beach'), isEmpty);
    backend.tokens = ['OK.'];
    await c.send('and now?');
    expect(
      backend.lastMessages!.map((m) => m.content).join(),
      isNot(contains('Like that day')),
    );
    c.onClose();
  });
}
