import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/widgets/mood/mood_face.dart';
import 'package:chirp_journal/widgets/mood/mood_inline_card.dart';
import 'package:chirp_journal/widgets/mood/mood_picker.dart';
import 'package:chirp_journal/widgets/mood/mood_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Nib's picked face loops, so settle with a fixed pump instead of
/// pumpAndSettle.
Future<void> _pump(WidgetTester tester) =>
    tester.pump(const Duration(milliseconds: 100));

Future<void> _show(WidgetTester tester, Widget picker) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: picker)),
    ),
  );
  await _pump(tester);
}

void main() {
  testWidgets('faces run awful to great, left to right', (tester) async {
    await _show(
      tester,
      MoodPicker(
        score: null,
        feelings: const [],
        onScore: (_) {},
        onFeelings: (_) {},
      ),
    );
    final xs = [
      for (final w in ['Awful', 'Bad', 'Okay', 'Good', 'Great'])
        tester.getCenter(find.text(w)).dx,
    ];
    expect(xs, orderedEquals([...xs]..sort()));
    expect(find.byType(MoodFace), findsNWidgets(5));
  });

  testWidgets('tapping Good picks 4', (tester) async {
    int? picked = -1;
    await _show(
      tester,
      MoodPicker(
        score: null,
        feelings: const [],
        onScore: (v) => picked = v,
        onFeelings: (_) {},
      ),
    );
    await tester.tap(find.text('Good'));
    await _pump(tester);
    expect(picked, 4);
  });

  testWidgets('tapping the picked face again clears it', (tester) async {
    int? picked = -1;
    await _show(
      tester,
      MoodPicker(
        score: 4,
        feelings: const [],
        onScore: (v) => picked = v,
        onFeelings: (_) {},
      ),
    );
    await tester.tap(find.text('Good'));
    await _pump(tester);
    expect(picked, isNull);
  });

  testWidgets('only the picked face is marked selected', (tester) async {
    await _show(
      tester,
      MoodPicker(
        score: 2,
        feelings: const [],
        onScore: (_) {},
        onFeelings: (_) {},
      ),
    );
    final faces = tester.widgetList<MoodFace>(find.byType(MoodFace)).toList();
    expect(
      [for (final f in faces) f.selected],
      [false, true, false, false, false],
    );
    expect(
      [for (final f in faces) f.animate],
      [false, true, false, false, false],
    );
  });

  testWidgets('feeling chips toggle in and out', (tester) async {
    List<String>? got;
    var feelings = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => MoodPicker(
                score: null,
                feelings: feelings,
                onScore: (_) {},
                onFeelings: (v) => setState(() => feelings = got = v),
              ),
            ),
          ),
        ),
      ),
    );
    await _pump(tester);

    await tester.tap(find.text('Calm'));
    await _pump(tester);
    expect(got, ['calm']);

    await tester.tap(find.text('Calm'));
    await _pump(tester);
    expect(got, isEmpty);
  });

  testWidgets('picked feelings keep the spec order', (tester) async {
    List<String>? got;
    await _show(
      tester,
      MoodPicker(
        score: null,
        feelings: const ['calm'],
        onScore: (_) {},
        onFeelings: (v) => got = v,
      ),
    );
    await tester.tap(find.text('Happy'));
    await _pump(tester);
    expect(got, ['happy', 'calm']);
  });

  testWidgets('feelings show in spec order', (tester) async {
    await _show(
      tester,
      MoodPicker(
        score: null,
        feelings: const [],
        onScore: (_) {},
        onFeelings: (_) {},
      ),
    );
    final chips = tester.widgetList<FilterChip>(find.byType(FilterChip));
    expect(
      [for (final c in chips) (c.label as Text).data],
      [
        'Happy',
        'Excited',
        'Proud',
        'Loved',
        'Grateful',
        'Calm',
        'Hopeful',
        'Nostalgic',
        'Tired',
        'Bored',
        'Sad',
        'Lonely',
        'Anxious',
        'Stressed',
        'Frustrated',
        'Angry',
        'Overwhelmed',
      ],
    );
  });

  testWidgets('multiScore mode toggles a set of scores', (tester) async {
    Set<int>? got;
    int? single = -1;
    var scores = <int>{5};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, setState) => MoodPicker(
                score: null,
                feelings: const [],
                onScore: (v) => single = v,
                onFeelings: (_) {},
                multiScore: true,
                scores: scores,
                onScores: (v) => setState(() => scores = got = v),
              ),
            ),
          ),
        ),
      ),
    );
    await _pump(tester);

    await tester.tap(find.text('Bad'));
    await _pump(tester);
    expect(got, {5, 2});

    await tester.tap(find.text('Great'));
    await _pump(tester);
    expect(got, {2});
    expect(single, -1, reason: 'onScore is not used in multiScore mode');
  });

  group('MoodSheet', () {
    testWidgets('saves every change to the entry', (tester) async {
      final entry = JournalModel(id: 'e1');
      final saved = <String>[];
      await _show(
        tester,
        MoodSheet(
          entry: entry,
          save: (e) async => saved.add('${e.mood} ${e.feelings}'),
        ),
      );
      expect(find.text('How did today feel?'), findsOneWidget);

      await tester.tap(find.text('Great'));
      await _pump(tester);
      await tester.tap(find.text('Tired'));
      await _pump(tester);
      await tester.tap(find.text('Great'));
      await _pump(tester);

      expect(saved, ['5 []', '5 [tired]', 'null [tired]']);
      expect(entry.mood, isNull);
      expect(entry.feelings, ['tired']);
    });

    testWidgets('Skip only when prompted, hint only when asked', (
      tester,
    ) async {
      final entry = JournalModel(id: 'e1');
      await _show(tester, MoodSheet(entry: entry, save: (_) async {}));
      expect(find.text('Skip'), findsNothing);
      expect(find.text('Done'), findsOneWidget);
      expect(find.textContaining('turn this off'), findsNothing);

      await _show(
        tester,
        MoodSheet(
          entry: entry,
          prompted: true,
          showHint: true,
          save: (_) async {},
        ),
      );
      expect(find.text('Skip'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(
        find.text('You can turn this off in Settings → Appearance.'),
        findsOneWidget,
      );
    });
  });

  testWidgets('inline card saves changes and closes', (tester) async {
    final entry = JournalModel(id: 'e1');
    var saves = 0;
    var changed = 0;
    var closed = 0;
    await _show(
      tester,
      MoodInlineCard(
        entry: entry,
        save: (_) async => saves++,
        onChanged: () => changed++,
        onClose: () => closed++,
      ),
    );
    await tester.tap(find.text('Okay'));
    await _pump(tester);
    expect(entry.mood, 3);
    expect((saves, changed), (1, 1));

    await tester.tap(find.byTooltip('Close'));
    await _pump(tester);
    expect(closed, 1);
  });
}
