import 'package:chirp_journal/screens/streaks/streak_calendar.dart';
import 'package:chirp_journal/services/streaks.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

final _today = DateTime(2026, 12, 11);
final _written = DateTime(2026, 12, 10);

StreakState _state() => StreakState(
  current: 2,
  longest: 2,
  freezes: 0,
  writtenToday: false,
  currentStart: DateTime(2026, 12, 9),
  days: {DateTime(2026, 12, 9): StreakDay.written, _written: StreakDay.written},
  repairable: null,
);

/// The fill of the circle drawn for [key]'s day.
Color? _fill(WidgetTester tester, Key key) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(of: find.byKey(key), matching: find.byType(DecoratedBox))
        .first,
  );
  return (box.decoration as BoxDecoration).color;
}

Border? _border(WidgetTester tester, Key key) {
  final box = tester.widget<DecoratedBox>(
    find
        .descendant(of: find.byKey(key), matching: find.byType(DecoratedBox))
        .first,
  );
  return (box.decoration as BoxDecoration).border as Border?;
}

void main() {
  for (final brightness in Brightness.values) {
    final theme = ThemeData(brightness: brightness);
    final scheme = theme.colorScheme;

    group('${brightness.name} theme', () {
      testWidgets('written days in the week row are a light tint', (
        tester,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: StreakWeek(state: _state(), today: _today),
            ),
          ),
        );
        final fill = _fill(tester, streakWeekDayKey(_written))!;
        expect(fill, writtenDayFill(scheme));
        expect(fill.a, lessThan(0.5));
        expect(fill.withValues(alpha: 1), scheme.primary.withValues(alpha: 1));
        // Today keeps the strong ring.
        expect(
          _border(tester, streakWeekDayKey(_today))?.top.color,
          scheme.primary,
        );
      });

      testWidgets('written days in the month are a light tint with plain '
          'numbers', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SingleChildScrollView(
                child: StreakMonthCalendar(state: _state(), today: _today),
              ),
            ),
          ),
        );
        final key = streakMonthDayKey(_written);
        expect(_fill(tester, key), writtenDayFill(scheme));
        final number = tester.renderObject<RenderParagraph>(
          find.descendant(of: find.byKey(key), matching: find.text('10')),
        );
        expect(number.text.style?.color, scheme.onSurface);
        expect(
          _border(tester, streakMonthDayKey(_today))?.top.color,
          scheme.primary,
        );
      });
    });
  }
}
