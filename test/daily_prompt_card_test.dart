import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:chirp_journal/widgets/prompts/daily_prompt_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _now = DateTime(2026, 12, 9, 15);

void main() {
  group('showDailyPromptCard', () {
    test('hidden when the setting is off', () {
      expect(showDailyPromptCard(const [], _now, settingOn: false), isFalse);
    });

    test('hidden once there is an entry today', () {
      final e = JournalModel(id: 'a', timestamp: DateTime(2026, 12, 9, 8));
      expect(showDailyPromptCard([e], _now, settingOn: true), isFalse);
    });

    test('shown when the last entry was yesterday', () {
      final e = JournalModel(id: 'a', timestamp: DateTime(2026, 12, 8, 23));
      expect(showDailyPromptCard([e], _now, settingOn: true), isTrue);
    });

    test('a deleted entry today does not count', () {
      final e = JournalModel(id: 'a', timestamp: DateTime(2026, 12, 9, 8))
        ..deletedAt = DateTime(2026, 12, 9, 9);
      expect(showDailyPromptCard([e], _now, settingOn: true), isTrue);
    });
  });

  testWidgets('card shows the prompt and writes from it', (tester) async {
    var tapped = 0;
    final prompt = promptById('gratitude-01')!;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DailyPromptCard(prompt: prompt, onWrite: () => tapped++),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text("Today's prompt"), findsOneWidget);
    expect(find.text(prompt.text), findsOneWidget);
    await tester.tap(find.text('Write'));
    expect(tapped, 1);
  });
}
