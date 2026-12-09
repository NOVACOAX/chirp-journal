import 'package:chirp_journal/services/mood_stats.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// "3 Dec: Good (4.3)", or "Week of 30 Nov: …" for a weekly point.
String trendTooltip(MoodPoint point, {required bool weekly}) {
  final date = DateFormat('d MMM').format(point.start);
  final word = moodScore(roundedScore(point.average))!.word;
  final period = weekly ? 'Week of $date' : date;
  return '$period: $word (${point.average.toStringAsFixed(1)})';
}

/// Whole days from [a] to [b], ignoring clock changes.
int _days(DateTime a, DateTime b) => DateTime.utc(
  b.year,
  b.month,
  b.day,
).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

/// Average mood per day or week on a 1-5 scale labelled with the words.
/// Empty slots ([points] null) leave a gap: no line is drawn across them.
class MoodTrendChart extends StatelessWidget {
  const MoodTrendChart({super.key, required this.points, required this.weekly});

  /// One slot per day (or per week when [weekly]), oldest first.
  final List<MoodPoint?> points;
  final bool weekly;

  /// Runs of consecutive non-null slots, as chart spots.
  List<List<FlSpot>> get _segments {
    final segments = <List<FlSpot>>[];
    List<FlSpot>? run;
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      if (p == null) {
        run = null;
        continue;
      }
      if (run == null) segments.add(run = []);
      run.add(FlSpot(i.toDouble(), p.average));
    }
    return segments;
  }

  /// Start of slot [i], counted from the first point that has data.
  DateTime? _slotStart(int i) {
    final k = points.indexWhere((p) => p != null);
    if (k < 0) return null;
    final s = points[k]!.start;
    final step = weekly ? 7 : 1;
    return DateTime(s.year, s.month, s.day + (i - k) * step);
  }

  String _summary() {
    var sum = 0.0;
    var count = 0;
    var slots = 0;
    for (final p in points) {
      if (p == null) continue;
      sum += p.average * p.count;
      count += p.count;
      slots++;
    }
    final unit = weekly
        ? (slots == 1 ? 'week' : 'weeks')
        : (slots == 1 ? 'day' : 'days');
    if (count == 0) return 'Mood trend: no moods';
    final word = moodScore(roundedScore(sum / count))!.word;
    return 'Mood trend: $slots $unit with a mood, on average $word';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final label = theme.textTheme.labelSmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final line = scheme.primary;

    // * Each dot is filled with its mood colour and ringed in the line colour.
    FlDotPainter dot(FlSpot spot) => FlDotCirclePainter(
      radius: 5,
      color: moodScore(roundedScore(spot.y))!.color(theme.brightness),
      strokeWidth: 1.5,
      strokeColor: line,
    );

    Widget bottomTitle(double value, TitleMeta meta) {
      final i = value.round();
      if (i != value || i < 0 || i >= points.length) {
        return const SizedBox.shrink();
      }
      final start = _slotStart(i);
      if (start == null) return const SizedBox.shrink();
      String? text;
      if (weekly) {
        // * The week holding the 1st of Jan, Apr, Jul or Oct gets its name,
        // * unless that 1st is outside the year shown (the last week of the
        // * year can hold next 1 January).
        final first = start.day == 1
            ? start
            : DateTime(start.year, start.month + 1);
        final year = _slotStart(points.length ~/ 2)!.year;
        if (_days(start, first) < 7 &&
            (first.month - 1) % 3 == 0 &&
            first.year == year) {
          text = DateFormat('MMM').format(first);
        }
      } else if ((start.day - 1) % 7 == 0) {
        text = '${start.day}';
      }
      if (text == null) return const SizedBox.shrink();
      return SideTitleWidget(
        meta: meta,
        child: Text(text, style: label),
      );
    }

    Widget leftTitle(double value, TitleMeta meta) {
      final mood = value == value.roundToDouble()
          ? moodScore(value.toInt())
          : null;
      if (mood == null) return const SizedBox.shrink();
      // * The gap keeps the first day's dot clear of the word.
      return SideTitleWidget(
        meta: meta,
        space: 12,
        child: Text(mood.word, style: label),
      );
    }

    return Semantics(
      label: _summary(),
      child: SizedBox(
        height: 200,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: (points.length - 1).clamp(1, 1 << 30).toDouble(),
            minY: 1,
            maxY: 5,
            clipData: const FlClipData.none(),
            borderData: FlBorderData(show: false),
            gridData: FlGridData(
              drawVerticalLine: false,
              horizontalInterval: 1,
              getDrawingHorizontalLine: (_) =>
                  FlLine(color: scheme.outlineVariant, strokeWidth: 1),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(),
              rightTitles: const AxisTitles(),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  interval: 1,
                  reservedSize: 56,
                  getTitlesWidget: leftTitle,
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  interval: 1,
                  reservedSize: 24,
                  getTitlesWidget: bottomTitle,
                ),
              ),
            ),
            lineBarsData: [
              for (final spots in _segments)
                LineChartBarData(
                  spots: spots,
                  color: line,
                  barWidth: 2,
                  isStrokeCapRound: true,
                  dotData: FlDotData(
                    getDotPainter: (spot, _, _, _) => dot(spot),
                  ),
                ),
            ],
            lineTouchData: LineTouchData(
              // * A hairline instead of fl_chart's thick bar and big dot.
              getTouchedSpotIndicator: (bar, indexes) => [
                for (final _ in indexes)
                  TouchedSpotIndicatorData(
                    FlLine(color: scheme.outlineVariant, strokeWidth: 1),
                    FlDotData(getDotPainter: (spot, _, _, _) => dot(spot)),
                  ),
              ],
              touchTooltipData: LineTouchTooltipData(
                getTooltipColor: (_) => scheme.inverseSurface,
                fitInsideHorizontally: true,
                fitInsideVertically: true,
                maxContentWidth: 220,
                getTooltipItems: (touched) {
                  // * Gaps split the line into several bars, so one touch can
                  // * land near two of them; show only the first.
                  final items = <LineTooltipItem?>[];
                  for (final spot in touched) {
                    final p = points[spot.x.round()];
                    items.add(
                      items.any((i) => i != null) || p == null
                          ? null
                          : LineTooltipItem(
                              trendTooltip(p, weekly: weekly),
                              theme.textTheme.bodySmall!.copyWith(
                                color: scheme.onInverseSurface,
                              ),
                            ),
                    );
                  }
                  return items;
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
