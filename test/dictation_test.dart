import 'package:chirp_journal/services/dictation.dart';
import 'package:chirp_journal/widgets/dictation/dictation_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_dictation.dart';

void main() {
  late FakeDictation fake;
  late QuillController quill;
  late DictationSession session;

  setUp(() {
    fake = FakeDictation();
    DictationSettings.useMemoryStore();
    quill = QuillController(
      document: Document()..insert(0, 'Hello '),
      selection: const TextSelection.collapsed(offset: 6),
    );
    session = DictationSession(
      dictation: fake,
      controller: quill,
      micAllowed: () async => true,
      phoneLocale: () => 'en-GB',
    );
  });

  tearDown(() => session.dispose());

  Future<void> pumpMic(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Column(
          children: [
            DictationBar(session: session),
            DictationMicButton(session: session),
          ],
        ),
      ),
    ),
  );

  testWidgets('mic explains when unavailable', (tester) async {
    fake.unavailable = DictationUnavailable.oldAndroid;
    await pumpMic(tester);
    await tester.tap(find.byType(DictationMicButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('Android 12'), findsOneWidget);
    expect(fake.started, isEmpty);
    expect(session.listening, isFalse);
  });

  testWidgets('finals are inserted at the cursor', (tester) async {
    await pumpMic(tester);
    await tester.tap(find.byType(DictationMicButton));
    await tester.pump();
    expect(fake.started, ['en-GB']);
    expect(session.listening, isTrue);
    fake.say('it was sunny');
    await tester.pump();
    expect(quill.document.toPlainText(), 'Hello it was sunny\n');
    fake.say('and warm');
    await tester.pump();
    expect(quill.document.toPlainText(), 'Hello it was sunny and warm\n');
    await tester.tap(find.byType(DictationMicButton));
    await tester.pump();
    expect(fake.stops, 1);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('words typed before a word get a space after', (tester) async {
    await pumpMic(tester);
    quill.updateSelection(
      const TextSelection.collapsed(offset: 0),
      ChangeSource.local,
    );
    await tester.tap(find.byType(DictationMicButton));
    await tester.pump();
    fake.say('Oh');
    await tester.pump();
    expect(quill.document.toPlainText(), 'Oh Hello \n');
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('tapping the mic off waits for the last words', (tester) async {
    fake.lastWords = 'with my sister.';
    await pumpMic(tester);
    await tester.tap(find.byType(DictationMicButton));
    await tester.pump();
    fake.say('I walked');
    fake.hear('with mice');
    await tester.pump();
    await tester.tap(find.byType(DictationMicButton));
    await tester.pumpAndSettle();
    expect(quill.document.toPlainText(), 'Hello I walked with my sister.\n');
    expect(session.listening, isFalse);
    expect(fake.stops, 1);
  });

  testWidgets('partial text shows in bar and clears on final', (tester) async {
    await pumpMic(tester);
    await tester.tap(find.byType(DictationMicButton));
    await tester.pump();
    fake.hear('it was');
    await tester.pump();
    expect(find.text('it was'), findsOneWidget);
    fake.say('it was sunny');
    await tester.pump();
    expect(find.text('it was'), findsNothing);
    await session.stop();
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('tapping stop keeps the words being said', (tester) async {
    await pumpMic(tester);
    await tester.tap(find.byType(DictationMicButton));
    await tester.pump();
    fake.hear('it was');
    await tester.pump();
    await tester.tap(find.byType(DictationMicButton));
    await tester.pump();
    expect(quill.document.toPlainText(), 'Hello it was\n');
    expect(fake.stops, 1);
    await tester.pump(const Duration(seconds: 6));
  });

  testWidgets('stops after 5 seconds of silence', (tester) async {
    await pumpMic(tester);
    await tester.tap(find.byType(DictationMicButton));
    await tester.pump();
    await tester.pump(const Duration(seconds: 4));
    fake.hear('still');
    await tester.pump(const Duration(seconds: 4));
    expect(session.listening, isTrue);
    await tester.pump(const Duration(seconds: 2));
    expect(session.listening, isFalse);
    expect(fake.stops, 1);
  });

  testWidgets('editor closing stops dictation', (tester) async {
    await pumpMic(tester);
    await tester.tap(find.byType(DictationMicButton));
    await tester.pump();
    session.dispose();
    expect(fake.stops, 1);
    session = DictationSession(
      dictation: fake,
      controller: quill,
      micAllowed: () async => true,
      phoneLocale: () => 'en-GB',
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 1));
  });

  testWidgets('offers model download when canDownloadModel', (tester) async {
    fake.unavailable = DictationUnavailable.noOfflineModel;
    fake.downloadable = true;
    await pumpMic(tester);
    await tester.tap(find.byType(DictationMicButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    expect(fake.downloads, ['en-GB']);
    expect(fake.started, isEmpty);
  });

  testWidgets('no microphone permission explains', (tester) async {
    session.dispose();
    session = DictationSession(
      dictation: fake,
      controller: quill,
      micAllowed: () async => false,
      phoneLocale: () => 'en-GB',
    );
    await pumpMic(tester);
    await tester.tap(find.byType(DictationMicButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('microphone'), findsOneWidget);
    expect(fake.started, isEmpty);
  });

  test('the chosen language beats the phone language', () {
    expect(session.locale, 'en-GB');
    DictationSettings.locale = 'fr-FR';
    expect(session.locale, 'fr-FR');
    DictationSettings.locale = null;
    expect(session.locale, 'en-GB');
  });
}
