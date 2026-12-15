import 'dart:math';

import 'package:chirp_journal/screens/nib/nib_chat_controller.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/nib_voice.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'support/fake_ai_backend.dart';
import 'support/journal_harness.dart';

void main() {
  final h = JournalHarness();
  late FakeAiBackend backend;

  NibChatController controller() => NibChatController(
    now: () => DateTime(2026, 12, 15, 9),
    random: Random(1),
  );

  setUp(() async {
    await h.setUp();
    Get.testMode = true;
    AiSettings.useMemoryStore();
    AiSettings.enabled = true;
    backend = FakeAiBackend();
    AiService.instance = AiService(
      backend: backend,
      modelPath: (id) async => '/m/$id',
    );
  });

  tearDown(h.tearDown);

  test('greeting appears with no model call', () {
    final c = controller();
    expect(c.turns.single.fromNib, isTrue);
    expect(nibGreetings[NibDaypart.morning], contains(c.turns.single.text));
    expect(backend.calls, isNot(contains('chat')));
  });

  test('send streams into the last Nib turn and sets reaction', () async {
    backend.tokens = ['<think></think>', '[cur', 'ious] How', ' was', ' it?'];
    final c = controller();
    final seen = <String>[];
    c.turns.listen((t) => seen.add(t.last.text));
    await c.send('I went to the beach');
    expect(c.turns.length, 3);
    expect(c.turns[1].fromNib, isFalse);
    expect(c.turns.last.text, 'How was it?');
    expect(c.reaction.value, NibReaction.curious);
    expect(seen, isNot(contains(contains('['))));
    expect(c.generating.value, isFalse);
    expect(backend.lastMessages!.first.role, 'system');
    expect(backend.lastMessages!.last.content, 'I went to the beach');
  });

  test('care card shows when needsCare fires and chat continues', () async {
    final c = controller();
    await c.send("I don't see the point of anything");
    expect(c.showCare.value, isTrue);
    expect(c.turns.last.fromNib, isTrue);
    expect(c.turns.last.text, 'Hi there.');
  });

  test(
    'a failed load shows the rest message and drops the empty turn',
    () async {
      backend.failChatLoad = true;
      final c = controller();
      await c.send('hello');
      expect(c.resting.value, isTrue);
      expect(c.turns.last.fromNib, isFalse);
      expect(c.generating.value, isFalse);
    },
  );

  test('summarise asks for the summary without tags', () async {
    final c = controller();
    await c.send('Work was a lot today');
    backend.tokens = ['[happy] I had a long day at work.'];
    final text = await c.summarise();
    expect(text, 'I had a long day at work.');
    expect(backend.lastMessages!.last.content, summaryRequest());
  });

  test('Save writes a kind nib entry with the edited text', () async {
    final id = await saveNibSummary('My edited day.', inVault: false);
    final saved = journalBox.values.singleWhere((e) => e.id == id);
    expect(saved.kind, 'nib');
    expect(saved.isNib, isTrue);
    expect(saved.privacyLevel, 0);
    expect(plainTextFromDelta(saved.json).trim(), 'My edited day.');
  });

  test('Save in the vault keeps it waiting for the vault', () async {
    final id = await saveNibSummary('Secret.', inVault: true);
    expect(journalBox.values.singleWhere((e) => e.id == id).privacyLevel, 1);
  });
}
