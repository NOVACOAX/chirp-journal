import 'dart:math';

import 'package:chirp_journal/screens/nib/nib_chat_controller.dart';
import 'package:chirp_journal/screens/nib/nib_chat_page.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/care_check.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'support/fake_ai_backend.dart';
import 'support/fake_dictation.dart';
import 'support/journal_harness.dart';

void main() {
  final h = JournalHarness();
  late FakeAiBackend backend;
  late NibChatController c;

  setUp(() async {
    await h.setUp();
    Get.testMode = true;
    AiSettings.useMemoryStore();
    AiSettings.enabled = true;
    Analytics.debugEvents = (_, _) {};
    backend = FakeAiBackend();
    AiService.instance = AiService(
      backend: backend,
      modelPath: (id) async => '/m/$id',
      chatIdle: Duration.zero,
    );
    c = NibChatController(random: Random(1));
  });

  tearDown(() async {
    Analytics.debugEvents = null;
    await h.tearDown();
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => NibChatPage(
                  controller: c,
                  dictation: FakeDictation(),
                  vaultExists: () => false,
                  showNib: false,
                ),
              ),
            ),
            child: const Text('host'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('host'));
    await tester.pumpAndSettle();
  }

  Future<void> say(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.tap(find.byTooltip('Send'));
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Back'));
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('back with one writer message leaves without asking', (
    tester,
  ) async {
    await open(tester);
    await say(tester, 'hello');
    expect(find.text('Hi there.'), findsOneWidget);
    await back(tester);
    expect(find.text('host'), findsOneWidget);
    expect(find.text('Keep this talk?'), findsNothing);
  });

  testWidgets('back with two asks for the summary', (tester) async {
    await open(tester);
    await say(tester, 'hello');
    await say(tester, 'long day');
    backend.tokens = ['I had a long day.'];
    await back(tester);
    expect(find.text('Keep this talk?'), findsOneWidget);
    expect(find.text('I had a long day.'), findsOneWidget);
    expect(find.text('Save in the vault'), findsNothing);
  });

  testWidgets("Don't save writes nothing to the box", (tester) async {
    await open(tester);
    await say(tester, 'hello');
    await say(tester, 'long day');
    await back(tester);
    await tester.tap(find.text("Don't save"));
    await tester.pumpAndSettle();
    expect(find.text('host'), findsOneWidget);
    expect(journalBox.isEmpty, isTrue);
  });

  testWidgets('care card shows and the chat goes on', (tester) async {
    await open(tester);
    await say(tester, 'I want to die');
    expect(
      find.text("You don't have to go through this alone"),
      findsOneWidget,
    );
    expect(find.text(nibCareReplies['en']!.first), findsOneWidget);
    expect(find.textContaining('medical, legal'), findsOneWidget);
    await say(tester, 'my brother is here now');
    expect(find.text('Hi there.'), findsOneWidget);
  });

  testWidgets('error state shows the rest message', (tester) async {
    backend.failChatLoad = true;
    await open(tester);
    await say(tester, 'hello');
    expect(find.text('Nib needs a rest, try again later'), findsOneWidget);
  });
}
