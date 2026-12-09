import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/moods/feeling_bars.dart';
import 'package:chirp_journal/screens/moods/mood_calendar.dart';
import 'package:chirp_journal/screens/moods/mood_links.dart';
import 'package:chirp_journal/screens/moods/mood_trend_chart.dart';
import 'package:chirp_journal/screens/moods/moods_screen.dart';
import 'package:chirp_journal/services/let_go_log.dart';
import 'package:chirp_journal/services/mood_stats.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/widgets/mood/mood_face.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

Future<void> _pump(WidgetTester tester) =>
    tester.pump(const Duration(milliseconds: 100));

Future<void> _show(
  WidgetTester tester,
  Widget child, {
  Brightness brightness = Brightness.light,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: brightness),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await _pump(tester);
}

BoxDecoration _cell(WidgetTester tester, DateTime day) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(
          of: find.byKey(moodDayKey(day)),
          matching: find.byType(DecoratedBox),
          matchRoot: true,
        )
        .first,
  );
  return box.decoration as BoxDecoration;
}

void main() {
  final december = DateTime(2026, 12);

  group('MoodCalendar', () {
    testWidgets('fills a day scored 5 with the soft Great tint', (
      tester,
    ) async {
      await _show(
        tester,
        MoodCalendar(
          entries: [
            JournalModel(id: 'a', timestamp: DateTime(2026, 12, 3, 9), mood: 5),
          ],
          period: december,
          year: false,
          onOpenEntry: (_) {},
        ),
      );
      final surface = ThemeData(
        brightness: Brightness.light,
      ).colorScheme.surface;
      expect(
        _cell(tester, DateTime(2026, 12, 3)).color,
        moodTint(const Color(0xFFD0500E), surface),
      );
    });

    testWidgets('rounds the day average to pick the colour', (tester) async {
      await _show(
        tester,
        MoodCalendar(
          entries: [
            JournalModel(id: 'a', timestamp: DateTime(2026, 12, 3, 9), mood: 5),
            JournalModel(
              id: 'b',
              timestamp: DateTime(2026, 12, 3, 20),
              mood: 4,
            ),
            JournalModel(
              id: 'c',
              timestamp: DateTime(2026, 12, 3, 21),
              mood: 4,
            ),
          ],
          period: december,
          year: false,
          onOpenEntry: (_) {},
        ),
      );
      final surface = ThemeData(
        brightness: Brightness.light,
      ).colorScheme.surface;
      expect(
        _cell(tester, DateTime(2026, 12, 3)).color,
        moodTint(const Color(0xFFEE9A5C), surface),
      );
    });

    testWidgets('uses dark colours on a dark theme', (tester) async {
      await _show(
        tester,
        MoodCalendar(
          entries: [
            JournalModel(id: 'a', timestamp: DateTime(2026, 12, 3, 9), mood: 1),
          ],
          period: december,
          year: false,
          onOpenEntry: (_) {},
        ),
        brightness: Brightness.dark,
      );
      final surface = ThemeData(
        brightness: Brightness.dark,
      ).colorScheme.surface;
      expect(
        _cell(tester, DateTime(2026, 12, 3)).color,
        moodTint(const Color(0xFF4F7FDC), surface),
      );
    });

    testWidgets('leaves an unscored day outlined only', (tester) async {
      await _show(
        tester,
        MoodCalendar(
          entries: [
            JournalModel(id: 'a', timestamp: DateTime(2026, 12, 3, 9), mood: 5),
            JournalModel(id: 'b', timestamp: DateTime(2026, 12, 5, 9)),
          ],
          period: december,
          year: false,
          onOpenEntry: (_) {},
        ),
      );
      for (final day in [DateTime(2026, 12, 4), DateTime(2026, 12, 5)]) {
        final d = _cell(tester, day);
        expect(d.color, isNull, reason: '$day');
        expect(d.border, isNotNull, reason: '$day');
      }
      expect(_cell(tester, DateTime(2026, 12, 3)).border, isNull);
    });

    testWidgets('month grid starts on Monday', (tester) async {
      // * 1 December 2026 is a Tuesday, so one blank comes first.
      await _show(
        tester,
        MoodCalendar(
          entries: const [],
          period: december,
          year: false,
          onOpenEntry: (_) {},
        ),
      );
      final monday = tester.getTopLeft(find.text('M').first);
      final first = tester.getTopLeft(
        find.byKey(moodDayKey(DateTime(2026, 12, 1))),
      );
      final seventh = tester.getTopLeft(
        find.byKey(moodDayKey(DateTime(2026, 12, 7))),
      );
      expect(first.dx, greaterThan(monday.dx + 10));
      expect(seventh.dx, lessThan(first.dx));
      expect(find.byKey(moodDayKey(DateTime(2026, 12, 31))), findsOneWidget);
      expect(find.byKey(moodDayKey(DateTime(2026, 11, 30))), findsNothing);
    });

    testWidgets('tapping a day with one entry opens it', (tester) async {
      String? opened;
      await _show(
        tester,
        MoodCalendar(
          entries: [
            JournalModel(id: 'a', timestamp: DateTime(2026, 12, 3, 9), mood: 5),
          ],
          period: december,
          year: false,
          onOpenEntry: (id) => opened = id,
        ),
      );
      await tester.tap(find.byKey(moodDayKey(DateTime(2026, 12, 3))));
      await _pump(tester);
      expect(opened, 'a');
    });

    testWidgets('tapping an empty day does nothing', (tester) async {
      String? opened;
      await _show(
        tester,
        MoodCalendar(
          entries: const [],
          period: december,
          year: false,
          onOpenEntry: (id) => opened = id,
        ),
      );
      await tester.tap(find.byKey(moodDayKey(DateTime(2026, 12, 3))));
      await _pump(tester);
      expect(opened, isNull);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('only days with entries are buttons', (tester) async {
      final handle = tester.ensureSemantics();
      await _show(
        tester,
        MoodCalendar(
          entries: [JournalModel(id: 'a', timestamp: DateTime(2026, 12, 3, 9))],
          period: december,
          year: false,
          onOpenEntry: (_) {},
        ),
      );
      bool isButton(DateTime day) => tester
          .getSemantics(find.byKey(moodDayKey(day)))
          .getSemanticsData()
          .flagsCollection
          .isButton;
      expect(isButton(DateTime(2026, 12, 3)), isTrue);
      expect(isButton(DateTime(2026, 12, 4)), isFalse);
      Finder inkIn(DateTime day) => find.descendant(
        of: find.byKey(moodDayKey(day)),
        matching: find.byType(InkWell),
      );
      expect(inkIn(DateTime(2026, 12, 3)), findsOneWidget);
      expect(inkIn(DateTime(2026, 12, 4)), findsNothing);
      handle.dispose();
    });

    testWidgets('future months in the year view cannot be tapped', (
      tester,
    ) async {
      DateTime? month;
      await _show(
        tester,
        MoodCalendar(
          entries: const [],
          period: DateTime(DateTime.now().year + 1),
          year: true,
          onOpenEntry: (_) {},
          onOpenMonth: (m) => month = m,
        ),
      );
      await tester.tap(find.text('Jan'));
      await _pump(tester);
      expect(month, isNull);
      for (final ink in tester.widgetList<InkWell>(find.byType(InkWell))) {
        expect(ink.onTap, isNull);
      }
    });

    testWidgets('a day with several entries lists them newest first', (
      tester,
    ) async {
      String? opened;
      await _show(
        tester,
        MoodCalendar(
          entries: [
            JournalModel(
              id: 'early',
              timestamp: DateTime(2026, 12, 3, 8),
              mood: 4,
              json: '[{"insert":"Morning walk\\nmore\\n"}]',
            ),
            JournalModel(
              id: 'late',
              timestamp: DateTime(2026, 12, 3, 21),
              mood: 2,
              json: '[{"insert":"Long evening\\n"}]',
            ),
          ],
          period: december,
          year: false,
          onOpenEntry: (id) => opened = id,
        ),
      );
      await tester.tap(find.byKey(moodDayKey(DateTime(2026, 12, 3))));
      await tester.pumpAndSettle();
      expect(opened, isNull);
      final late = tester.getTopLeft(find.text('Long evening'));
      final early = tester.getTopLeft(find.text('Morning walk'));
      expect(late.dy, lessThan(early.dy));
      expect(find.text('more'), findsNothing);
      await tester.tap(find.text('Morning walk'));
      await tester.pumpAndSettle();
      expect(opened, 'early');
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('legend shows the five faces with their words', (tester) async {
      await _show(
        tester,
        MoodCalendar(
          entries: const [],
          period: december,
          year: false,
          onOpenEntry: (_) {},
        ),
      );
      expect(find.byType(MoodFace), findsNWidgets(5));
      for (final word in ['Great', 'Good', 'Okay', 'Bad', 'Awful']) {
        expect(find.text(word), findsOneWidget);
      }
      for (final face in tester.widgetList<MoodFace>(find.byType(MoodFace))) {
        expect(face.size, 20);
      }
    });

    testWidgets('year view draws twelve months and colours a day', (
      tester,
    ) async {
      DateTime? month;
      await _show(
        tester,
        MoodCalendar(
          entries: [
            JournalModel(id: 'a', timestamp: DateTime(2026, 3, 14, 9), mood: 5),
          ],
          period: DateTime(2026),
          year: true,
          onOpenEntry: (_) {},
          onOpenMonth: (m) => month = m,
        ),
      );
      for (final name in ['Jan', 'Jun', 'Dec']) {
        expect(find.text(name), findsOneWidget);
      }
      expect(find.byKey(moodDayKey(DateTime(2026, 2, 28))), findsOneWidget);
      expect(find.byKey(const ValueKey('mood-day-2026-2-29')), findsNothing);
      final surface = ThemeData(
        brightness: Brightness.light,
      ).colorScheme.surface;
      expect(
        _cell(tester, DateTime(2026, 3, 14)).color,
        moodTint(const Color(0xFFD0500E), surface),
      );
      await tester.tap(find.text('Mar'));
      await _pump(tester);
      expect(month, DateTime(2026, 3));
    });
  });

  group('MoodTrendChart', () {
    MoodPoint point(DateTime d, double avg) =>
        MoodPoint(start: d, average: avg, count: 1);

    testWidgets('splits the line at gaps', (tester) async {
      await _show(
        tester,
        SizedBox(
          height: 240,
          child: MoodTrendChart(
            points: [
              point(DateTime(2026, 12, 1), 4),
              point(DateTime(2026, 12, 2), 3),
              null,
              point(DateTime(2026, 12, 4), 5),
              null,
              null,
              point(DateTime(2026, 12, 7), 2),
              point(DateTime(2026, 12, 8), 2.5),
            ],
            weekly: false,
          ),
        ),
      );
      final chart = tester.widget<LineChart>(find.byType(LineChart));
      final bars = chart.data.lineBarsData;
      expect(bars.map((b) => b.spots.map((s) => s.x).toList()).toList(), [
        [0.0, 1.0],
        [3.0],
        [6.0, 7.0],
      ]);
      expect(chart.data.minY, 1);
      expect(chart.data.maxY, 5);
      final primary = ThemeData(
        brightness: Brightness.light,
      ).colorScheme.primary;
      for (final bar in bars) {
        expect(bar.color, primary);
        expect(bar.barWidth, 2);
      }
    });

    test('tooltip names the period, word and average', () {
      expect(
        trendTooltip(point(DateTime(2026, 12, 3), 4.26), weekly: false),
        '3 Dec: Good (4.3)',
      );
      expect(
        trendTooltip(point(DateTime(2026, 11, 30), 2.5), weekly: true),
        'Week of 30 Nov: Okay (2.5)',
      );
    });
  });

  group('FeelingBars', () {
    testWidgets('shows each feeling with its count', (tester) async {
      await _show(
        tester,
        const FeelingBars(
          counts: [FeelingCount('calm', 3), FeelingCount('tired', 1)],
        ),
      );
      expect(find.text('Calm'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
      expect(find.text('Tired'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('bars use the feeling colour, Other the outline colour', (
      tester,
    ) async {
      await _show(
        tester,
        const FeelingBars(
          counts: [FeelingCount('calm', 4), FeelingCount('other', 2)],
        ),
      );
      final theme = ThemeData(brightness: Brightness.light);
      BoxDecoration bar(String id) =>
          tester
                  .widget<DecoratedBox>(
                    find.descendant(
                      of: find.byKey(ValueKey('feeling-bar-$id')),
                      matching: find.byType(DecoratedBox),
                    ),
                  )
                  .decoration
              as BoxDecoration;
      expect(bar('calm').color, const Color(0xFFEE9A5C));
      expect(bar('calm').borderRadius, BorderRadius.circular(4));
      expect(bar('other').color, theme.colorScheme.outline);
      expect(find.text('Other'), findsOneWidget);
      // * The longest bar is the most common feeling.
      final calm = tester.getSize(
        find.byKey(const ValueKey('feeling-bar-calm')),
      );
      final other = tester.getSize(
        find.byKey(const ValueKey('feeling-bar-other')),
      );
      expect(calm.width, greaterThan(other.width));
    });
    testWidgets('bars scale to the top named feeling; Other clamps', (
      tester,
    ) async {
      await _show(
        tester,
        const FeelingBars(
          counts: [
            FeelingCount('calm', 3),
            FeelingCount('tired', 1),
            FeelingCount('other', 6),
          ],
        ),
      );
      double width(String id) =>
          tester.getSize(find.byKey(ValueKey('feeling-bar-$id'))).width;
      // * Calm (3) is the longest named bar; Other (6) is no longer than it.
      expect(width('other'), width('calm'));
      expect(width('tired'), closeTo(width('calm') / 3, 0.01));
    });
  });

  group('MoodLinks', () {
    testWidgets('renders nothing when both lists are empty', (tester) async {
      await _show(tester, const MoodLinks(brighter: [], harder: []));
      expect(find.byType(Text), findsNothing);
      expect(find.byType(MoodFace), findsNothing);
    });

    testWidgets('lists brighter and harder names with face, word, count', (
      tester,
    ) async {
      await _show(
        tester,
        const MoodLinks(
          brighter: [
            MoodLink(
              kind: MoodLinkKind.label,
              name: 'hiking',
              average: 4.6,
              count: 3,
            ),
          ],
          harder: [
            MoodLink(
              kind: MoodLinkKind.place,
              name: 'Office',
              average: 2.2,
              count: 4,
            ),
          ],
        ),
      );
      expect(find.text('Brighter days'), findsOneWidget);
      expect(find.text('Harder days'), findsOneWidget);
      expect(find.text('hiking'), findsOneWidget);
      expect(find.text('Office'), findsOneWidget);
      expect(find.text('Great'), findsOneWidget);
      expect(find.text('Bad'), findsOneWidget);
      expect(find.text('3 entries'), findsOneWidget);
      expect(find.text('4 entries'), findsOneWidget);
      final faces = tester.widgetList<MoodFace>(find.byType(MoodFace));
      expect(faces.map((f) => f.score), [5, 2]);
    });

    testWidgets('hides a side that has nothing', (tester) async {
      await _show(
        tester,
        const MoodLinks(
          brighter: [
            MoodLink(
              kind: MoodLinkKind.label,
              name: 'hiking',
              average: 4.6,
              count: 3,
            ),
          ],
          harder: [],
        ),
      );
      expect(find.text('Brighter days'), findsOneWidget);
      expect(find.text('Harder days'), findsNothing);
    });
  });

  group('MoodsScreen let-go line', () {
    final log = LetGoLog.instance;

    setUp(log.times.clear);
    tearDown(log.times.clear);

    Future<void> open(WidgetTester tester) async {
      await tester.pumpWidget(const GetMaterialApp(home: MoodsScreen()));
      await tester.pump(const Duration(milliseconds: 100));
    }

    testWidgets('counts the let-gos in the month shown', (tester) async {
      final now = DateTime.now();
      log.times.addAll([
        DateTime(now.year, now.month, 1, 9).millisecondsSinceEpoch,
        DateTime(now.year, now.month, 2, 9).millisecondsSinceEpoch,
        // * Last month, so outside the range.
        DateTime(
          now.year,
          now.month,
          1,
        ).subtract(const Duration(days: 1)).millisecondsSinceEpoch,
      ]);
      await open(tester);
      expect(find.text('Let go 2 times'), findsOneWidget);
    });

    testWidgets('says "time" for one', (tester) async {
      log.times.add(DateTime.now().millisecondsSinceEpoch);
      await open(tester);
      expect(find.text('Let go 1 time'), findsOneWidget);
    });

    testWidgets('shows nothing when there are none', (tester) async {
      await open(tester);
      expect(find.textContaining('Let go'), findsNothing);
    });

    testWidgets('the year view counts the whole year', (tester) async {
      final now = DateTime.now();
      log.times.addAll([
        DateTime(now.year, 1, 2).millisecondsSinceEpoch,
        DateTime(now.year, now.month, 1, 9).millisecondsSinceEpoch,
        DateTime(now.year, now.month, 1, 10).millisecondsSinceEpoch,
      ]);
      await open(tester);
      await tester.tap(find.text('Year'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Let go 3 times'), findsOneWidget);
    });
  });
}
