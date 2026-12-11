import 'package:chirp_journal/services/streaks.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// The fill of a written day: a light tint of the theme colour, so today's
/// ring in the full colour still stands out.
Color writtenDayFill(ColorScheme scheme) =>
    scheme.primary.withValues(alpha: 0.28);

/// Key of the day [day] in a [StreakWeek].
Key streakWeekDayKey(DateTime day) =>
    ValueKey('streak-week-${day.year}-${day.month}-${day.day}');

/// Key of the cell for [day] in a [StreakMonthCalendar].
Key streakMonthDayKey(DateTime day) =>
    ValueKey('streak-month-${day.year}-${day.month}-${day.day}');

/// The colour of a frozen day's snowflake.
Color freezeColor(Brightness brightness) => brightness == Brightness.dark
    ? const Color(0xFF9CC8F5)
    : const Color(0xFF3F7CC4);

const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

/// How a day is drawn: written ●, written today ● in today's ring, frozen
/// ❄, today not written yet ○, still to come ·. Missed days, and days before
/// the first written one, are left plain.
enum _Mark { written, writtenToday, frozen, today, future, plain }

_Mark _markFor(DateTime day, DateTime today, StreakState state) {
  if (day.isAfter(today)) return _Mark.future;
  final how = state.days[day];
  if (day == today) {
    return how == StreakDay.written ? _Mark.writtenToday : _Mark.today;
  }
  if (how == StreakDay.written) return _Mark.written;
  if (how == StreakDay.frozen) return _Mark.frozen;
  return _Mark.plain;
}

String _label(DateTime day, _Mark mark) {
  final date = DateFormat('EEEE d MMMM').format(day);
  return switch (mark) {
    _Mark.written => '$date, written',
    _Mark.writtenToday => '$date, today, written',
    _Mark.frozen => '$date, frozen: a freeze kept the streak going',
    _Mark.today => '$date, today, not written yet',
    _Mark.future => '$date, still to come',
    _Mark.plain => date,
  };
}

/// Monday to Sunday of the week holding [today], each day with its mark.
class StreakWeek extends StatelessWidget {
  const StreakWeek({super.key, required this.state, required this.today});

  final StreakState state;

  /// Today's local midnight.
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final monday = DateTime(
      today.year,
      today.month,
      today.day - today.weekday + 1,
    );
    return Row(
      children: [
        for (var i = 0; i < 7; i++)
          Expanded(
            child: _weekDay(
              theme,
              DateTime(monday.year, monday.month, monday.day + i),
              _letters[i],
            ),
          ),
      ],
    );
  }

  Widget _weekDay(ThemeData theme, DateTime day, String letter) {
    final mark = _markFor(day, today, state);
    return Semantics(
      key: streakWeekDayKey(day),
      label: _label(day, mark),
      excludeSemantics: true,
      child: Column(
        children: [
          Text(
            letter,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: day == today ? FontWeight.w700 : null,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox.square(dimension: 28, child: _weekMark(theme, mark)),
        ],
      ),
    );
  }

  Widget _weekMark(ThemeData theme, _Mark mark) {
    final scheme = theme.colorScheme;
    return switch (mark) {
      _Mark.written || _Mark.writtenToday => DecoratedBox(
        decoration: BoxDecoration(
          color: writtenDayFill(scheme),
          shape: BoxShape.circle,
          border: mark == _Mark.writtenToday
              ? Border.all(color: scheme.primary, width: 2)
              : null,
        ),
      ),
      _Mark.frozen => Icon(
        Icons.ac_unit,
        size: 26,
        color: freezeColor(theme.brightness),
      ),
      _Mark.today => DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: scheme.primary, width: 2),
        ),
      ),
      _Mark.future => Center(
        child: SizedBox.square(
          dimension: 6,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.outline,
              shape: BoxShape.circle,
            ),
          ),
        ),
      ),
      _Mark.plain => const SizedBox.shrink(),
    };
  }
}

/// A month of days with the same marks as [StreakWeek], and arrows to step
/// back as far as the first month with a written day and forward to the
/// current month.
class StreakMonthCalendar extends StatefulWidget {
  const StreakMonthCalendar({
    super.key,
    required this.state,
    required this.today,
  });

  final StreakState state;

  /// Today's local midnight.
  final DateTime today;

  @override
  State<StreakMonthCalendar> createState() => _StreakMonthCalendarState();
}

class _StreakMonthCalendarState extends State<StreakMonthCalendar> {
  late DateTime _month = _current;

  DateTime get _current => DateTime(widget.today.year, widget.today.month);

  /// The month of the first written day, or this month with none.
  DateTime get _first {
    DateTime? first;
    widget.state.days.forEach((day, how) {
      if (how != StreakDay.written) return;
      if (first == null || day.isBefore(first!)) first = day;
    });
    final f = first;
    if (f == null || f.isAfter(_current)) return _current;
    return DateTime(f.year, f.month);
  }

  /// [_month] kept between the first month and this one, should the
  /// journal or the date change under it.
  DateTime get _shown {
    final first = _first;
    if (_month.isBefore(first)) return first;
    if (_month.isAfter(_current)) return _current;
    return _month;
  }

  void _step(int by) =>
      setState(() => _month = DateTime(_shown.year, _shown.month + by));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final month = _shown;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous month',
              icon: const Icon(Icons.chevron_left),
              onPressed: month.isAfter(_first) ? () => _step(-1) : null,
            ),
            Expanded(
              child: Text(
                DateFormat('MMMM yyyy').format(month),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Next month',
              icon: const Icon(Icons.chevron_right),
              onPressed: month.isBefore(_current) ? () => _step(1) : null,
            ),
          ],
        ),
        const SizedBox(height: 8),
        _grid(theme, month),
      ],
    );
  }

  Widget _grid(ThemeData theme, DateTime month) {
    final days = DateTime(month.year, month.month + 1, 0).day;
    final blanks = month.weekday - 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // * A row, not grid cells, so the letters keep their full height
        // * at large text sizes. Spaced like the grid's columns.
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              spacing: 4,
              children: [
                for (final letter in _letters)
                  Expanded(
                    child: Text(
                      letter,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        GridView.count(
          crossAxisCount: 7,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
          children: [
            for (var i = 0; i < blanks; i++) const SizedBox.shrink(),
            for (var d = 1; d <= days; d++)
              _cell(theme, DateTime(month.year, month.month, d)),
          ],
        ),
      ],
    );
  }

  Widget _cell(ThemeData theme, DateTime day) {
    final scheme = theme.colorScheme;
    final mark = _markFor(day, widget.today, widget.state);
    final style = theme.textTheme.bodyMedium;
    final number = Text('${day.day}');
    final Widget child = switch (mark) {
      _Mark.written || _Mark.writtenToday => DecoratedBox(
        decoration: BoxDecoration(
          color: writtenDayFill(scheme),
          shape: BoxShape.circle,
          border: mark == _Mark.writtenToday
              ? Border.all(color: scheme.primary, width: 2)
              : null,
        ),
        child: Center(
          child: DefaultTextStyle.merge(
            style: style?.copyWith(
              color: scheme.onSurface,
              fontWeight: mark == _Mark.writtenToday
                  ? FontWeight.w700
                  : FontWeight.w600,
            ),
            child: number,
          ),
        ),
      ),
      _Mark.frozen => DecoratedBox(
        decoration: BoxDecoration(
          color: freezeColor(theme.brightness).withValues(alpha: 0.16),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: Icon(
            Icons.ac_unit,
            size: 20,
            color: freezeColor(theme.brightness),
          ),
        ),
      ),
      _Mark.today => DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: scheme.primary, width: 2),
        ),
        child: Center(
          child: DefaultTextStyle.merge(
            style: style?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w700,
            ),
            child: number,
          ),
        ),
      ),
      _Mark.future || _Mark.plain => Center(
        child: DefaultTextStyle.merge(
          style: style?.copyWith(
            color: mark == _Mark.future
                ? scheme.onSurfaceVariant.withValues(alpha: 0.5)
                : scheme.onSurfaceVariant,
          ),
          child: number,
        ),
      ),
    };
    return Semantics(
      key: streakMonthDayKey(day),
      label: _label(day, mark),
      excludeSemantics: true,
      child: Padding(padding: const EdgeInsets.all(2), child: child),
    );
  }
}
