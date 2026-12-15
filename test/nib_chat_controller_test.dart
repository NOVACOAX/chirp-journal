import 'dart:math';

import 'package:chirp_journal/screens/nib/nib_chat_controller.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/care_check.dart';
import 'package:chirp_journal/services/ai/nib_voice.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/nib/care_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'support/fake_ai_backend.dart';
import 'support/journal_harness.dart';

void main() {
  final h = JournalHarness();
  late FakeAiBackend backend;
  final events = <(String, Map<String, Object>?)>[];

  NibChatController controller() => NibChatController(
    now: () => DateTime(2026, 12, 15, 9),
    random: Random(1),
  );

  setUp(() async {
    await h.setUp();
    Get.testMode = true;
    AiSettings.useMemoryStore();
    AiSettings.enabled = true;
    events.clear();
    Analytics.debugEvents = (name, p) => events.add((name, p));
    backend = FakeAiBackend();
    AiService.instance = AiService(
      backend: backend,
      modelPath: (id) async => '/m/$id',
    );
  });

  tearDown(() async {
    Analytics.debugEvents = null;
    await h.tearDown();
  });

  test('the care card is counted once each time it appears, with no '
      'details', () async {
    final c = controller();
    await c.send('I went to the beach');
    expect(events, isEmpty);
    await c.send('I want to die');
    await c.send('I hate myself');
    expect(events, [(careCardEvent, null)]);
    c.showCare.value = false;
    await c.send('I want to die');
    expect(events, [(careCardEvent, null), (careCardEvent, null)]);
  });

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

  test('a message in danger gets the written reply, never the model', () async {
    final c = controller();
    await c.send("I don't want to be here anymore");
    expect(c.showCare.value, isTrue);
    expect(c.turns.last.fromNib, isTrue);
    expect(c.turns.last.text, nibCareReplies['en']!.first);
    expect(backend.calls, isNot(contains('chat')));
    expect(c.reaction.value, NibReaction.sad);
    expect(c.generating.value, isFalse);
    // * A second one isn't answered with the same words.
    await c.send('I want to die');
    expect(c.turns.last.text, nibCareReplies['en']![1]);
    // * The talk goes on.
    await c.send('my brother is here now');
    expect(c.turns.last.text, 'Hi there.');
  });

  test('the written reply works when the model cannot load', () async {
    backend.failChatLoad = true;
    final c = controller();
    await c.send('me quiero morir');
    expect(c.turns.last.text, nibCareReplies['es']!.first);
    expect(c.resting.value, isFalse);
  });

  test('a very low message shows the card and Nib still replies', () async {
    final c = controller();
    await c.send('I hate myself');
    expect(c.showCare.value, isTrue);
    expect(c.turns.last.text, 'Hi there.');
  });

  test(
    "the writer's words said back never show, even while streaming",
    () async {
      backend.tokens = ['[sad] I', ' hate myself', ' too.', " What's", ' up?'];
      final c = controller();
      final seen = <String>[];
      c.turns.listen((t) => seen.add(t.last.fromNib ? t.last.text : ''));
      await c.send('I hate myself');
      expect(c.turns.last.text, "What's up?");
      expect(seen.where((t) => t.contains('hate') || t == 'I'), isEmpty);
    },
  );

  test('a reply that only says the words back becomes a plain one', () async {
    backend.tokens = ['[sad] Are you repeating what I say?'];
    final c = controller();
    await c.send('Are you repeating what I say?');
    expect(c.turns.last.text, nibListening);
  });

  test('the model sees the sample exchanges before the talk', () async {
    final c = controller();
    await c.send('Work was a lot today');
    final sent = backend.lastMessages!;
    expect(
      sent.sublist(1, 1 + nibExamples.length).map((m) => m.content),
      nibExamples.map((m) => m.content),
    );
    expect(sent.length, nibExamples.length + 2);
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

  test("Nib's greeting isn't sent to the model", () async {
    final c = controller();
    final greeting = c.turns.first.text;
    await c.send('Work was a lot today');
    final sent = backend.lastMessages!;
    expect(sent.map((m) => m.content), isNot(contains(greeting)));
    expect(sent[1].role, 'user');
  });

  test('warming up reads what every message starts with', () async {
    final c = controller()..warmUp();
    await c.send('Work was a lot today');
    expect(backend.calls.where((m) => m == 'chat').length, 2);
    expect(backend.calls.where((m) => m == 'loadChat').length, 1);
    final warmed = backend.allMessages.first;
    final sent = backend.allMessages.last;
    expect(
      sent.take(warmed.length).map((m) => m.content),
      warmed.map((m) => m.content),
    );
    expect(c.turns.last.text, 'Hi there.');
  });

  test('a warm-up that fails says nothing until a message is sent', () async {
    backend.failChatLoad = true;
    final c = controller()..warmUp();
    await Future<void>.delayed(Duration.zero);
    expect(c.resting.value, isFalse);
    await c.send('hello');
    expect(c.resting.value, isTrue);
  });

  test('summarise asks for the summary without tags', () async {
    final c = controller();
    await c.send('Work was a lot today');
    backend.tokens = ['[happy] I had a long day at work.'];
    final text = await c.summarise();
    expect(text, 'I had a long day at work.');
    // * Its own instructions, an example, and only the writer's lines: with
    // * Nib's in there too, the model made up more of them.
    final sent = backend.lastMessages!;
    expect(sent.first.content, summaryRequest());
    expect(sent.length, summaryExample.length + 2);
    expect(sent.last.role, 'user');
    expect(sent.last.content, 'Work was a lot today');
  });

  test('summary drops transcript labels and Nib lines', () async {
    final c = controller();
    await c.send('Work was a lot today');
    backend.tokens = ['Me: Work was a lot today.\nNib: How was it?\nMe: Long.'];
    expect(await c.summarise(), 'Work was a lot today.\nLong.');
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
