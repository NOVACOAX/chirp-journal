import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/backgrounds/mood_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

ColorScheme _scheme(Brightness b) =>
    ColorScheme.fromSeed(seedColor: const Color(0xFF6750A4), brightness: b);

Finder _painted() => find.descendant(
  of: find.byType(MoodBackground),
  matching: find.byKey(moodBackgroundPaintKey),
);

Future<void> _pump(
  WidgetTester tester,
  JournalModel entry, {
  bool highContrast = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(
          size: const Size(400, 800),
          highContrast: highContrast,
        ),
        child: SizedBox(
          width: 400,
          height: 800,
          child: MoodBackground(entry: entry),
        ),
      ),
    ),
  );
}

void main() {
  setUp(() => appData.value = AppData());

  test('text stays at 7:1 over every doodle', () {
    for (final b in Brightness.values) {
      final scheme = _scheme(b);
      for (final s in moodScores) {
        final bg = Color.alphaBlend(
          doodleStroke(s.value, scheme),
          scheme.surface,
        );
        expect(
          _contrast(scheme.onSurface, bg),
          greaterThanOrEqualTo(7),
          reason: '${s.word} in $b',
        );
      }
    }
  });

  test('okay uses onSurface', () {
    for (final b in Brightness.values) {
      final scheme = _scheme(b);
      expect(doodleStroke(3, scheme), scheme.onSurface.withValues(alpha: 0.14));
    }
  });

  test('other scores use their mood colour', () {
    final light = _scheme(Brightness.light);
    final dark = _scheme(Brightness.dark);
    expect(doodleStroke(5, light), moodScore(5)!.light.withValues(alpha: 0.34));
    expect(doodleStroke(1, dark), moodScore(1)!.dark.withValues(alpha: 0.26));
  });

  testWidgets('paints for every score', (tester) async {
    for (final s in moodScores) {
      await _pump(tester, JournalModel(id: 'e${s.value}', mood: s.value));
      expect(tester.takeException(), isNull);
      expect(_painted(), findsOneWidget, reason: s.word);
    }
  });

  testWidgets('paints for every feeling on its own', (tester) async {
    for (final f in feelings) {
      await _pump(tester, JournalModel(id: 'f-${f.id}', feelings: [f.id]));
      expect(tester.takeException(), isNull);
      expect(_painted(), findsOneWidget, reason: f.id);
    }
  });

  testWidgets('nothing without a mood', (tester) async {
    await _pump(tester, JournalModel(id: 'e1'));
    expect(_painted(), findsNothing);
  });

  testWidgets('nothing when setting off', (tester) async {
    appData.value.moodBackgrounds = false;
    await _pump(tester, JournalModel(id: 'e1', mood: 4));
    expect(_painted(), findsNothing);
  });

  testWidgets('nothing in high contrast', (tester) async {
    await _pump(tester, JournalModel(id: 'e1', mood: 4), highContrast: true);
    expect(_painted(), findsNothing);
  });

  testWidgets('hidden from screen readers', (tester) async {
    await _pump(tester, JournalModel(id: 'e1', mood: 4));
    expect(
      find.ancestor(of: _painted(), matching: find.byType(ExcludeSemantics)),
      findsWidgets,
    );
  });
}
