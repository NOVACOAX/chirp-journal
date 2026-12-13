import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/mood_stats.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/widgets/mood/mood_face.dart';
import 'package:chirp_journal/widgets/vault/vault_close_guard.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// Key of the cell for [day] in a [MoodCalendar].
Key moodDayKey(DateTime day) =>
    ValueKey('mood-day-${day.year}-${day.month}-${day.day}');

/// A month (7 columns, Monday first) or a year (12 small months) of days,
/// each filled with a soft tint of its rounded average mood. Days without a
/// score are outlined only. A legend of the five faces sits underneath.
///
/// Tapping a day with one entry opens it; with several, a sheet lists them
/// newest first. In the year view the days are too small to tap, so tapping
/// a month calls [onOpenMonth] instead.
class MoodCalendar extends StatelessWidget {
  const MoodCalendar({
    super.key,
    required this.entries,
    required this.period,
    required this.year,
    required this.onOpenEntry,
    this.onOpenMonth,
  });

  /// Visible entries; deleted and undated ones are skipped.
  final List<JournalModel> entries;

  /// The first day of the month, or of the year when [year] is set.
  final DateTime period;
  final bool year;
  final ValueChanged<String> onOpenEntry;

  /// Called with the first day of a month tapped in the year view.
  final ValueChanged<DateTime>? onOpenMonth;

  DateTime get _last => year
      ? DateTime(period.year, 12, 31)
      : DateTime(period.year, period.month + 1, 0);

  @override
  Widget build(BuildContext context) {
    final averages = dailyAverages(entries, period, _last);
    final byDay = <DateTime, List<JournalModel>>{};
    for (final e in entries) {
      final at = e.timestamp?.toLocal();
      if (e.isDeleted || at == null) continue;
      (byDay[DateTime(at.year, at.month, at.day)] ??= []).add(e);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (year)
          _YearGrid(
            year: period.year,
            averages: averages,
            onOpenMonth: onOpenMonth,
          )
        else
          _MonthGrid(
            month: period,
            averages: averages,
            hasEntries: byDay.containsKey,
            onTapDay: (day) => _openDay(context, day, byDay[day] ?? const []),
          ),
        const SizedBox(height: 16),
        const MoodLegend(),
      ],
    );
  }

  void _openDay(BuildContext context, DateTime day, List<JournalModel> list) {
    if (list.isEmpty) return;
    if (list.length == 1) {
      onOpenEntry(list.single.id!);
      return;
    }
    final sorted = [...list]
      ..sort((a, b) => b.timestamp!.compareTo(a.timestamp!));
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => VaultCloseGuard(
        entries: sorted,
        child: SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                child: Text(
                  DateFormat('EEEE d MMMM').format(day),
                  style: Theme.of(sheet).textTheme.titleMedium,
                ),
              ),
              for (final e in sorted)
                ListTile(
                  leading: moodScore(e.mood) == null
                      ? const SizedBox(width: 32)
                      : MoodFace(score: e.mood!, size: 32),
                  title: Text(
                    _firstLine(e),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    DateFormat(
                      'EEE d MMM',
                    ).add_jm().format(e.timestamp!.toLocal()),
                  ),
                  onTap: () {
                    Navigator.of(sheet).pop();
                    onOpenEntry(e.id!);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _firstLine(JournalModel e) {
  final text = plainTextFromDelta(e.json).trim();
  return text.isEmpty ? 'No text' : text.split('\n').first.trim();
}

/// The tint for a day's average, or null for a day without a score.
Color? _fill(double? average, ThemeData theme) {
  if (average == null) return null;
  final mood = moodScore(roundedScore(average))!;
  return moodTint(mood.color(theme.brightness), theme.colorScheme.surface);
}

String _dayLabel(DateTime day, double? average) {
  final date = DateFormat('d MMMM').format(day);
  if (average == null) return '$date, no mood';
  return '$date, ${moodScore(roundedScore(average))!.word}';
}

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.month,
    required this.averages,
    required this.hasEntries,
    required this.onTapDay,
  });

  final DateTime month;
  final Map<DateTime, double> averages;

  /// Whether a day has any entry; only those days can be tapped.
  final bool Function(DateTime day) hasEntries;
  final ValueChanged<DateTime> onTapDay;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final blanks = DateTime(month.year, month.month).weekday - 1;
    final today = DateUtils.dateOnly(DateTime.now());
    GridView grid(List<Widget> children, {double aspect = 1}) => GridView.count(
      crossAxisCount: 7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
      childAspectRatio: aspect,
      children: children,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(
          child: grid(aspect: 2, [
            for (final letter in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
              Center(
                child: Text(
                  letter,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ]),
        ),
        grid([
          for (var i = 0; i < blanks; i++) const SizedBox.shrink(),
          for (var d = 1; d <= days; d++)
            _dayCell(theme, DateTime(month.year, month.month, d), today),
        ]),
      ],
    );
  }

  Widget _dayCell(ThemeData theme, DateTime day, DateTime today) {
    final average = averages[day];
    final fill = _fill(average, theme);
    final radius = BorderRadius.circular(10);
    final tappable = hasEntries(day);
    final number = Center(
      child: Text(
        '${day.day}',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurface,
          fontWeight: day == today ? FontWeight.w700 : null,
        ),
      ),
    );
    return Semantics(
      key: moodDayKey(day),
      button: tappable,
      label: _dayLabel(day, average),
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: fill,
          borderRadius: radius,
          border: fill == null
              ? Border.all(color: theme.colorScheme.outlineVariant)
              : null,
        ),
        child: tappable
            ? Material(
                type: MaterialType.transparency,
                child: InkWell(
                  borderRadius: radius,
                  onTap: () => onTapDay(day),
                  child: number,
                ),
              )
            : number,
      ),
    );
  }
}

class _YearGrid extends StatelessWidget {
  const _YearGrid({
    required this.year,
    required this.averages,
    required this.onOpenMonth,
  });

  final int year;
  final Map<DateTime, double> averages;
  final ValueChanged<DateTime>? onOpenMonth;

  @override
  Widget build(BuildContext context) {
    final today = DateTime.now();
    final now = DateTime(today.year, today.month);
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 560 ? 4 : 3;
        const gap = 12.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (var m = 1; m <= 12; m++)
              SizedBox(
                width: width,
                child: _MiniMonth(
                  month: DateTime(year, m),
                  averages: averages,
                  // * Months still to come have nothing to open.
                  onTap: onOpenMonth == null || DateTime(year, m).isAfter(now)
                      ? null
                      : () => onOpenMonth!(DateTime(year, m)),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _MiniMonth extends StatelessWidget {
  const _MiniMonth({
    required this.month,
    required this.averages,
    required this.onTap,
  });

  final DateTime month;
  final Map<DateTime, double> averages;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final days = DateTime(month.year, month.month + 1, 0).day;
    final blanks = month.weekday - 1;
    final scored = averages.keys.where(
      (d) => d.year == month.year && d.month == month.month,
    );
    return Semantics(
      button: onTap != null,
      label:
          '${DateFormat('MMMM').format(month)}, '
          '${scored.length} ${scored.length == 1 ? 'day' : 'days'} with a mood',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                DateFormat('MMM').format(month),
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 4),
              GridView.count(
                crossAxisCount: 7,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 2,
                crossAxisSpacing: 2,
                children: [
                  for (var i = 0; i < blanks; i++) const SizedBox.shrink(),
                  for (var d = 1; d <= days; d++)
                    _cell(theme, DateTime(month.year, month.month, d)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cell(ThemeData theme, DateTime day) {
    final fill = _fill(averages[day], theme);
    return DecoratedBox(
      key: moodDayKey(day),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(3),
        border: fill == null
            ? Border.all(color: theme.colorScheme.outlineVariant, width: 0.5)
            : null,
      ),
    );
  }
}

/// The five faces, awful to great, with their words.
class MoodLegend extends StatelessWidget {
  const MoodLegend({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 16,
      runSpacing: 8,
      children: [
        for (final mood in moodScores.reversed)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MoodFace(score: mood.value, size: 20),
              const SizedBox(width: 6),
              Text(mood.word, style: theme.textTheme.bodySmall),
            ],
          ),
      ],
    );
  }
}
