import 'package:chirp_journal/screens/settings/dictation_settings.dart';
import 'package:chirp_journal/services/dictation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_dictation.dart';

void main() {
  setUp(DictationSettings.useMemoryStore);

  testWidgets('settings list phone language first and save a pick', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: DictationSettingsScreen(dictation: FakeDictation())),
    );
    await tester.pumpAndSettle();
    final labels = tester
        .widgetList<RadioListTile<String?>>(find.byType(RadioListTile<String?>))
        .map((t) => (t.title as Text).data)
        .toList();
    expect(labels.first, 'Phone language');
    expect(labels, hasLength(3));
    await tester.tap(find.byType(RadioListTile<String?>).at(2));
    await tester.pump();
    expect(DictationSettings.locale, 'fr-FR');
    expect(find.text('French (FR)'), findsOneWidget);
  });
}
