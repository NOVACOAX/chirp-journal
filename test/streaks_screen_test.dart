import 'dart:io';
import 'dart:typed_data';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/streaks/streak_calendar.dart';
import 'package:chirp_journal/screens/streaks/streaks_screen.dart';
import 'package:chirp_journal/services/badges.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/services/streak_service.dart';
import 'package:chirp_journal/services/streaks.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/badges/badge_art.dart';
import 'package:chirp_journal/widgets/drawers_widget.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';

// * Friday 11 December 2026.
final _now = DateTime(2026, 12, 11, 12);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Written every day from 1 October to today, except a frozen Wednesday
/// 9 December.
StreakState _state() {
  final days = <DateTime, StreakDay>{};
  for (
    var d = DateTime(2026, 10, 1);
    !d.isAfter(DateTime(2026, 12, 11));
    d = DateTime(d.year, d.month, d.day + 1)
  ) {
    days[d] = StreakDay.written;
  }
  days[DateTime(2026, 12, 9)] = StreakDay.frozen;
  return StreakState(
    current: 23,
    longest: 41,
    freezes: 1,
    writtenToday: true,
    currentStart: DateTime(2026, 11, 19),
    days: days,
    repairable: null,
  );
}

int _ms(DateTime at) => at.millisecondsSinceEpoch;

void main() {
  final service = StreakService.instance;

  setUp(() {
    service.clock = () => _now;
    service.state.value = _state();
    service.earned.assignAll({
      'streak-1': _ms(DateTime(2026, 11, 7, 12)),
      'streak-2': _ms(DateTime(2026, 11, 30, 12)),
      'entries-1': _ms(DateTime(2026, 12, 3, 12)),
      // * From a hand-edited import: ignored.
      'sparkles-9': _ms(DateTime(2026, 12, 4, 12)),
    });
    allJournalEntries.assignAll([
      for (var i = 0; i < 23; i++)
        JournalModel(id: 'e$i', timestamp: DateTime(2026, 12, 1, 9 + i % 10)),
    ]);
  });

  tearDown(() {
    service.clock = DateTime.now;
    service.state.value = StreakState.empty;
    service.earned.clear();
    allJournalEntries.clear();
    Get.reset();
  });

  Future<void> show(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: StreaksScreen()));
    await _settle(tester);
  }

  testWidgets('shows the current and longest streak', (tester) async {
    await show(tester);
    // * Not find.text: 23 is also a day in the month grid.
    expect(tester.widget<Text>(find.byKey(streakCountKey)).data, '23');
    expect(find.text('day streak'), findsOneWidget);
    expect(find.text('Longest: 41 days'), findsOneWidget);
  });

  testWidgets('shows freezes held and how they are earned', (tester) async {
    await show(tester);
    expect(
      find.text('1 freeze. You earn one every 7 days in a row.'),
      findsOneWidget,
    );
  });

  testWidgets('a frozen day in this week shows the freeze mark', (
    tester,
  ) async {
    await show(tester);
    Finder mark(DateTime day, IconData icon) => find.descendant(
      of: find.byKey(streakWeekDayKey(day)),
      matching: find.byIcon(icon),
    );
    expect(mark(DateTime(2026, 12, 9), Icons.ac_unit), findsOneWidget);
    expect(mark(DateTime(2026, 12, 8), Icons.ac_unit), findsNothing);
    // * The month grid shows it too.
    expect(
      find.descendant(
        of: find.byKey(streakMonthDayKey(DateTime(2026, 12, 9))),
        matching: find.byIcon(Icons.ac_unit),
      ),
      findsOneWidget,
    );
  });

  testWidgets('this week marks written, today unwritten and future days', (
    tester,
  ) async {
    final days = Map.of(_state().days)..remove(DateTime(2026, 12, 11));
    service.state.value = StreakState(
      current: 22,
      longest: 41,
      freezes: 1,
      writtenToday: false,
      currentStart: DateTime(2026, 11, 19),
      days: days,
      repairable: null,
    );
    await show(tester);
    String label(DateTime day) => tester
        .getSemantics(find.byKey(streakWeekDayKey(day)))
        .getSemanticsData()
        .label;
    expect(label(DateTime(2026, 12, 7)), contains('written'));
    expect(label(DateTime(2026, 12, 9)), contains('frozen'));
    expect(label(DateTime(2026, 12, 11)), contains('not written yet'));
    expect(label(DateTime(2026, 12, 12)), contains('still to come'));
  });

  testWidgets('month arrows stop at the first written month and today', (
    tester,
  ) async {
    await show(tester);
    IconButton button(String tooltip) => tester.widget<IconButton>(
      find.ancestor(
        of: find.byTooltip(tooltip),
        matching: find.byType(IconButton),
      ),
    );
    expect(find.text('December 2026'), findsOneWidget);
    expect(button('Next month').onPressed, isNull);

    await tester.tap(find.byTooltip('Previous month'));
    await _settle(tester);
    expect(find.text('November 2026'), findsOneWidget);
    expect(button('Next month').onPressed, isNotNull);

    await tester.tap(find.byTooltip('Previous month'));
    await _settle(tester);
    expect(find.text('October 2026'), findsOneWidget);
    expect(button('Previous month').onPressed, isNull);
  });

  testWidgets('earned badges show their top tier, the rest greyed', (
    tester,
  ) async {
    await show(tester);
    final art = {
      for (final a in tester.widgetList<BadgeArt>(find.byType(BadgeArt)))
        a.kind: a,
    };
    expect(art.length, BadgeKind.values.length);
    expect(art[BadgeKind.streak]!.tier, BadgeTier.silver);
    expect(art[BadgeKind.entries]!.tier, BadgeTier.bronze);
    expect(art[BadgeKind.moods]!.tier, isNull);
    expect(art[BadgeKind.weekends]!.tier, isNull);
    for (final (i, kind) in BadgeKind.values.indexed) {
      expect(art[kind]!.phase, Duration(milliseconds: 700 * i));
    }
  });

  testWidgets('each badge shows progress to its next tier', (tester) async {
    await show(tester);
    // * 23 entries, bronze earned, silver at 100.
    expect(find.text('23 / 100'), findsOneWidget);
    // * Longest streak 41, silver earned, gold at 100.
    expect(find.text('41 / 100'), findsOneWidget);
    // * No photos yet, bronze at 10.
    expect(find.text('0 / 10'), findsOneWidget);
  });

  testWidgets('tapping a badge shows what it is for and when it was earned', (
    tester,
  ) async {
    await show(tester);
    await tester.tap(find.text(badgeTitle(BadgeKind.entries)));
    await _settle(tester);
    expect(find.byType(BottomSheet), findsOneWidget);
    final sheet = find.byType(BottomSheet);
    expect(
      find.descendant(
        of: sheet,
        matching: find.text(badgeTitle(BadgeKind.entries)),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: sheet,
        matching: find.textContaining(
          badgeDescription(BadgeKind.entries, BadgeTier.bronze),
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(of: sheet, matching: find.textContaining('3 Dec 2026')),
      findsOneWidget,
    );
  });

  testWidgets('a badge tile can be opened by a screen reader', (tester) async {
    final handle = tester.ensureSemantics();
    await show(tester);
    final node = tester.getSemantics(
      find.bySemanticsLabel(RegExp('^${badgeTitle(BadgeKind.entries)},')),
    );
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    handle.dispose();
  });

  testWidgets('a badge tile reads out its tier, date and progress', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await show(tester);
    expect(
      find.bySemanticsLabel(
        'Steady flame, silver, earned 30 Nov 2026, 41 of 100 for gold',
      ),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel('Mood watcher, not earned yet, 0 of 7 for bronze'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a tier reached but not yet stored says so, with no bar', (
    tester,
  ) async {
    // * 105 entries: silver reached, only bronze stored so far.
    allJournalEntries.assignAll([
      for (var i = 0; i < 105; i++)
        JournalModel(id: 'e$i', timestamp: DateTime(2026, 12, 1, 9)),
    ]);
    await show(tester);
    final tile = find.ancestor(
      of: find.text(badgeTitle(BadgeKind.entries)),
      matching: find.byType(InkWell),
    );
    expect(
      find.descendant(of: tile, matching: find.text('Silver reached')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: tile, matching: find.byType(LinearProgressIndicator)),
      findsNothing,
    );
    expect(find.text('100 / 100'), findsNothing);
    final art = tester.widget<BadgeArt>(
      find.descendant(of: tile, matching: find.byType(BadgeArt)),
    );
    expect(art.tier, BadgeTier.bronze);
  });

  testWidgets('month weekday letters fit at large text sizes', (tester) async {
    tester.view.physicalSize = const Size(640, 4000);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(const MaterialApp(home: StreaksScreen()));
    await _settle(tester);
    final letters = find.descendant(
      of: find.byType(StreakMonthCalendar),
      matching: find.text('M'),
    );
    final paragraph = tester.renderObject<RenderParagraph>(letters);
    // * Laid out at least as tall as its text, so nothing is cut off.
    expect(
      paragraph.size.height,
      greaterThanOrEqualTo(paragraph.textSize.height),
    );
    final firstDay = find.byKey(streakMonthDayKey(DateTime(2026, 12, 1)));
    expect(
      tester.getRect(letters).bottom,
      lessThanOrEqualTo(tester.getRect(firstDay).top),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('with nothing written yet, Nib invites a first entry', (
    tester,
  ) async {
    service.state.value = StreakState.empty;
    service.earned.clear();
    allJournalEntries.clear();
    await show(tester);
    expect(find.text('Write today to start a streak.'), findsOneWidget);
    final nib = tester.widget<NibMascot>(find.byType(NibMascot));
    expect(nib.animation, NibAnimation.idle);
    expect(find.text('day streak'), findsNothing);
  });

  testWidgets('opened after midnight, the screen shows the new day', (
    tester,
  ) async {
    final temp = Directory.systemTemp.createTempSync('streaks_screen_test');
    await tester.runAsync(() async {
      Hive.init(temp.path);
      await Hive.openBox<dynamic>(
        StreakService.boxName('user1'),
        bytes: Uint8List(0),
      );
      await service.open('user1');
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        await service.close();
        await Hive.close();
      });
      temp.deleteSync(recursive: true);
    });
    // * Written Wednesday and Thursday; Friday not yet.
    allJournalEntries.assignAll([
      for (final d in [9, 10])
        JournalModel(
          id: '${DateTime(2026, 12, d, 9).microsecondsSinceEpoch}',
          timestamp: DateTime(2026, 12, d, 9),
          json: '[{"insert":"Hello\\n"}]',
        ),
    ]);
    service.clock = () => DateTime(2026, 12, 11, 23, 59);
    service.recompute();
    expect(service.state.value.current, 2);

    // * Past midnight Friday is missed, with no freeze to cover it.
    service.clock = () => DateTime(2026, 12, 12, 0, 1);
    await show(tester);
    expect(tester.widget<Text>(find.byKey(streakCountKey)).data, '0');
    expect(
      tester
          .getSemantics(find.byKey(streakWeekDayKey(DateTime(2026, 12, 12))))
          .getSemanticsData()
          .label,
      contains('today, not written yet'),
    );
  });

  testWidgets('opening the screen while the streak is shown elsewhere does '
      'not rebuild during build', (tester) async {
    final temp = Directory.systemTemp.createTempSync('streaks_screen_test');
    await tester.runAsync(() async {
      Hive.init(temp.path);
      await Hive.openBox<dynamic>(
        StreakService.boxName('user1'),
        bytes: Uint8List(0),
      );
      await service.open('user1');
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        await service.close();
        await Hive.close();
      });
      temp.deleteSync(recursive: true);
    });
    // * The stored state is stale, so opening the screen works out a new one.
    service.state.value = _state();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => Column(
              children: [
                // * Like the drawer's streak line, which stays built.
                Obx(() => Text('line ${service.state.value.current}')),
                TextButton(
                  onPressed: () => Navigator.of(c).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const StreaksScreen(),
                    ),
                  ),
                  child: const Text('open'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    expect(find.text('line 23'), findsOneWidget);

    await tester.tap(find.text('open'));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.byType(StreaksScreen), findsOneWidget);
    expect(service.state.value.current, isNot(23));
  });

  testWidgets('the drawer streak line shows the count and opens /streaks', (
    tester,
  ) async {
    String? opened;
    await tester.pumpWidget(
      GetMaterialApp(
        initialRoute: '/',
        getPages: [
          GetPage(
            name: '/',
            page: () => Scaffold(
              drawer: AppDrawers().mainDrawer(SearchController()),
              body: Builder(
                builder: (c) => TextButton(
                  onPressed: () => Scaffold.of(c).openDrawer(),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
          GetPage(
            name: RouteClass.streaks,
            page: () {
              opened = RouteClass.streaks;
              return const Scaffold(body: Text('streaks route'));
            },
          ),
        ],
      ),
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
    expect(find.text('23 days'), findsOneWidget);

    service.state.value = StreakState.empty;
    await tester.pump();
    expect(find.text('0 days'), findsOneWidget);

    await tester.tap(find.text('Streaks'));
    await _settle(tester);
    expect(opened, RouteClass.streaks);
    expect(find.text('streaks route'), findsOneWidget);
  });
}
