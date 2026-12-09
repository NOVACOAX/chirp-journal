import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/journal/journal_page.dart';
import 'package:chirp_journal/screens/moods/feeling_bars.dart';
import 'package:chirp_journal/screens/moods/mood_calendar.dart';
import 'package:chirp_journal/screens/moods/mood_links.dart';
import 'package:chirp_journal/screens/moods/mood_trend_chart.dart';
import 'package:chirp_journal/services/let_go_log.dart';
import 'package:chirp_journal/services/mood_stats.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

enum MoodRange { month, year }

/// Mood analytics for a month or a year: calendar, trend, feelings and what
/// goes with brighter or harder days. The maths lives in `mood_stats.dart`
/// and the drawing in the widgets beside this file; this page only holds the
/// range and wires them up. Entries open on top, so back returns here.
class MoodsScreen extends StatefulWidget {
  const MoodsScreen({super.key});

  @override
  State<MoodsScreen> createState() => _MoodsScreenState();
}

class _MoodsScreenState extends State<MoodsScreen> {
  MoodRange _range = MoodRange.month;

  /// The month shown; the year view shows its year. Kept when switching so
  /// Year then Month comes back to the same month.
  DateTime _month = _thisMonth();

  static DateTime _thisMonth() {
    final now = DateTime.now();
    return DateTime(now.year, now.month);
  }

  bool get _isMonth => _range == MoodRange.month;

  DateTime get _from => _isMonth ? _month : DateTime(_month.year);

  DateTime get _to => _isMonth
      ? DateTime(_month.year, _month.month + 1, 0)
      : DateTime(_month.year, 12, 31);

  bool get _canGoForward {
    final now = _thisMonth();
    return _isMonth ? _month.isBefore(now) : _month.year < now.year;
  }

  void _step(int by) {
    setState(() {
      final next = _isMonth
          ? DateTime(_month.year, _month.month + by)
          : DateTime(_month.year + by, _month.month);
      final now = _thisMonth();
      _month = next.isAfter(now) ? now : next;
    });
  }

  void _showMonth(DateTime month) {
    if (month.isAfter(_thisMonth())) return;
    setState(() {
      _range = MoodRange.month;
      _month = month;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Moods')),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _rangeBar(context),
                  Obx(() => _letGoLine(context)),
                  const SizedBox(height: 16),
                  Obx(() => _body(context, _visibleEntries())),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Entries analytics may show: not deleted and not in the vault.
  List<JournalModel> _visibleEntries() => [
    for (final e in journalEntriesList)
      if (e.privacyLevel == 0 && !e.isDeleted) e,
  ];

  Widget _rangeBar(BuildContext context) {
    final theme = Theme.of(context);
    final unit = _isMonth ? 'month' : 'year';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<MoodRange>(
          segments: const [
            ButtonSegment(value: MoodRange.month, label: Text('Month')),
            ButtonSegment(value: MoodRange.year, label: Text('Year')),
          ],
          selected: {_range},
          onSelectionChanged: (s) => setState(() => _range = s.single),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton(
              tooltip: 'Previous $unit',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => _step(-1),
            ),
            Expanded(
              child: Text(
                _isMonth
                    ? DateFormat('MMMM yyyy').format(_month)
                    : '${_month.year}',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
            ),
            IconButton(
              tooltip: 'Next $unit',
              icon: const Icon(Icons.chevron_right),
              onPressed: _canGoForward ? () => _step(1) : null,
            ),
          ],
        ),
      ],
    );
  }

  /// How many rants were let go in the range shown. Nothing when none.
  Widget _letGoLine(BuildContext context) {
    final count = LetGoLog.instance.countBetween(_from, _to);
    if (count == 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(
        count == 1 ? 'Let go 1 time' : 'Let go $count times',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _body(BuildContext context, List<JournalModel> entries) {
    final from = _from;
    final to = _to;
    final hasScores = dailyAverages(entries, from, to).isNotEmpty;
    final feelings = feelingCounts(entries, from, to);
    if (!hasScores && feelings.isEmpty) return const _Empty();

    final trend = _isMonth
        ? dailyTrend(entries, from, to)
        : weeklyTrend(entries, from, to);
    final links = moodLinks(entries, from, to);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MoodCalendar(
          entries: entries,
          period: from,
          year: !_isMonth,
          onOpenEntry: openEntry,
          onOpenMonth: _showMonth,
        ),
        if (hasScores) ...[
          _Heading(_isMonth ? 'Daily mood' : 'Weekly mood'),
          MoodTrendChart(points: trend, weekly: !_isMonth),
        ],
        if (feelings.isNotEmpty) ...[
          const _Heading('Feelings'),
          FeelingBars(counts: feelings),
        ],
        if (links.brighter.isNotEmpty || links.harder.isNotEmpty) ...[
          const _Heading('What goes with your moods'),
          MoodLinks(brighter: links.brighter, harder: links.harder),
        ],
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 32, bottom: 12),
      child: Semantics(
        header: true,
        child: Text(text, style: Theme.of(context).textTheme.titleMedium),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 48),
      child: Column(
        children: [
          const NibMascot.expression(NibExpression.curious, size: 140),
          const SizedBox(height: 16),
          Text(
            'Add a mood to an entry to see patterns here.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyLarge?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
