import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/widgets/mood/mood_prompt.dart';
import 'package:chirp_journal/widgets/two_pane_scaffold.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _text = '[{"insert":"Went for a walk.\\n"}]';
const _blank = '[{"insert":"  \\n"}]';

JournalModel _entry({
  String? json = _text,
  List<String> videos = const [],
  int? mood,
  List<String> feelings = const [],
  DateTime? deletedAt,
}) => JournalModel(
  id: 'e1',
  json: json,
  videos: videos,
  mood: mood,
  feelings: feelings,
  deletedAt: deletedAt,
);

void main() {
  group('shouldAskForMood', () {
    bool ask(JournalModel e, {bool settingOn = true, bool isNew = true}) =>
        shouldAskForMood(e, settingOn: settingOn, isNew: isNew);

    test('asks for a new entry with text', () {
      expect(ask(_entry()), isTrue);
    });

    test('asks for a new entry with only a video (quick action case)', () {
      expect(ask(_entry(json: null, videos: ['v.mp4'])), isTrue);
    });

    test('not for a re-opened entry', () {
      expect(ask(_entry(), isNew: false), isFalse);
    });

    test('not when the setting is off', () {
      expect(ask(_entry(), settingOn: false), isFalse);
    });

    test('not when it has a score', () {
      expect(ask(_entry(mood: 3)), isFalse);
    });

    test('not when it has only feelings', () {
      expect(ask(_entry(feelings: ['calm'])), isFalse);
    });

    test('not when empty (no text, no media)', () {
      expect(ask(_entry(json: null)), isFalse);
      expect(ask(_entry(json: _blank)), isFalse);
    });

    test('not when deleted', () {
      expect(ask(_entry(deletedAt: DateTime(2026, 12, 8))), isFalse);
    });
  });

  group('NewEntries', () {
    tearDown(NewEntries.clearAll);

    test('mark, isNew, clear', () {
      expect(NewEntries.isNew('a'), isFalse);
      NewEntries.mark('a');
      NewEntries.mark('b');
      expect(NewEntries.isNew('a'), isTrue);
      NewEntries.clear('a');
      expect(NewEntries.isNew('a'), isFalse);
      expect(NewEntries.isNew('b'), isTrue);
    });

    test('clearAll forgets every id', () {
      NewEntries.mark('a');
      NewEntries.mark('b');
      NewEntries.clearAll();
      expect(NewEntries.isNew('a'), isFalse);
      expect(NewEntries.isNew('b'), isFalse);
    });
  });

  group('TwoPaneScaffold.beforeCloseDetail', () {
    testWidgets('back on a phone waits for it before closing the detail', (
      tester,
    ) async {
      final events = <String>[];
      var showDetail = true;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) => SizedBox(
              width: 400,
              child: TwoPaneScaffold(
                minWidth: 800,
                mainPane: const Text('list'),
                detailBuilder: (_, _, _) => const Text('detail'),
                showDetail: showDetail,
                setShowDetail: (value) {
                  events.add('close');
                  setState(() => showDetail = value);
                },
                beforeCloseDetail: () async {
                  events.add('before');
                  await Future<void>.delayed(const Duration(milliseconds: 50));
                  events.add('after');
                },
              ),
            ),
          ),
        ),
      );

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.maybePop();
      await tester.pump();
      expect(events, ['before']);

      await tester.pump(const Duration(milliseconds: 60));
      expect(events, ['before', 'after', 'close']);
      expect(find.text('detail'), findsNothing);
    });

    testWidgets('a second back while waiting does not ask twice', (
      tester,
    ) async {
      var asked = 0;
      var closed = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: TwoPaneScaffold(
            minWidth: 10000,
            mainPane: const Text('list'),
            detailBuilder: (_, _, _) => const Text('detail'),
            showDetail: true,
            setShowDetail: (_) => closed++,
            beforeCloseDetail: () async {
              asked++;
              await Future<void>.delayed(const Duration(milliseconds: 50));
            },
          ),
        ),
      );

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.maybePop();
      await tester.pump();
      navigator.maybePop();
      await tester.pump(const Duration(milliseconds: 60));
      expect(asked, 1);
      expect(closed, 1);
    });
  });
}
