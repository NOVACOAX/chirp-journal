import 'package:chirp_journal/services/movie_plan.dart';
import 'package:chirp_journal/widgets/clips/movie_maker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// What the writer chose besides the clips.
class MovieRequest {
  const MovieRequest({
    required this.shape,
    required this.keepSound,
    required this.rangeText,
  });

  final MovieShape shape;
  final bool keepSound;

  /// For the outro, e.g. "December 2026".
  final String rangeText;
}

/// "14.5 seconds", "6 seconds", "1 second".
String movieSecondsText(Duration d) {
  final ms = d.inMilliseconds;
  if (ms % 1000 == 0) {
    final s = ms ~/ 1000;
    return s == 1 ? '1 second' : '$s seconds';
  }
  return '${(ms / 1000).toStringAsFixed(1)} seconds';
}

/// Opens the Make a movie sheet.
Future<void> showMovieSheet() async {
  final context = Get.context;
  if (context == null) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => MovieSheet(
      now: DateTime.now(),
      sources: MovieSources.app(),
      onMake: (plan, request) async {
        Navigator.of(sheet).pop();
        await makeMovie(plan, request);
      },
    ),
  );
}

/// Range, shape and sound for a movie, with how long it will be.
class MovieSheet extends StatefulWidget {
  const MovieSheet({
    super.key,
    required this.now,
    required this.sources,
    required this.onMake,
  });

  final DateTime now;
  final MovieSources sources;
  final Future<void> Function(MoviePlan plan, MovieRequest request) onMake;

  @override
  State<MovieSheet> createState() => _MovieSheetState();
}

class _MovieSheetState extends State<MovieSheet> {
  MovieRange _range = MovieRange.thisMonth;
  DateTimeRange? _custom;
  MovieShape _shape = MovieShape.portrait;
  bool _keepSound = true;
  MoviePlan? _plan;
  int _fetching = 0;
  int _run = 0;

  ({DateTime from, DateTime to}) get _dates =>
      movieDates(_range, widget.now, from: _custom?.start, to: _custom?.end);

  @override
  void initState() {
    super.initState();
    _replan();
  }

  Future<void> _replan() async {
    final run = ++_run;
    setState(() {
      _plan = null;
      _fetching = 0;
    });
    final d = _dates;
    final plan = await planWithFetch(
      d.from,
      d.to,
      sources: widget.sources,
      onFetching: (n) {
        if (mounted && run == _run) setState(() => _fetching = n);
      },
    );
    if (!mounted || run != _run) return;
    setState(() {
      _plan = plan;
      _fetching = 0;
    });
  }

  Future<void> _pick(MovieRange r) async {
    if (r == MovieRange.custom) {
      final d = _dates;
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: DateTime(widget.now.year, 12, 31),
        initialDateRange: _custom ?? DateTimeRange(start: d.from, end: d.to),
      );
      if (picked == null) return;
      _custom = picked;
    }
    _range = r;
    await _replan();
  }

  String _label(MovieRange r) => switch (r) {
    MovieRange.thisMonth => 'This month',
    MovieRange.lastMonth => 'Last month',
    MovieRange.thisYear => 'This year',
    MovieRange.custom => 'Custom dates',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plan = _plan;
    final count = plan?.clips.length ?? 0;
    final lines = <Widget>[];
    if (_fetching > 0) {
      lines.add(
        Row(
          children: [
            const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 12),
            Text(
              _fetching == 1
                  ? 'Fetching 1 clip…'
                  : 'Fetching $_fetching clips…',
            ),
          ],
        ),
      );
    } else if (plan != null) {
      lines.add(
        Text(
          count == 0
              ? 'No clips in these dates'
              : '$count ${count == 1 ? 'clip' : 'clips'} · '
                    '${movieSecondsText(plan.length)}',
          style: theme.textTheme.titleMedium,
        ),
      );
      final skipped = plan.missing.length;
      if (skipped > 0) {
        lines.add(
          Text(
            skipped == 1
                ? '1 day skipped (video not on this phone yet)'
                : '$skipped days skipped (video not on this phone yet)',
            style: theme.textTheme.bodySmall,
          ),
        );
      }
    }
    final d = _dates;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Make a movie', style: theme.textTheme.titleLarge),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in MovieRange.values)
                  ChoiceChip(
                    label: Text(_label(r)),
                    selected: _range == r,
                    onSelected: (_) => _pick(r),
                  ),
              ],
            ),
            if (_range == MovieRange.custom) ...[
              const SizedBox(height: 8),
              Text(movieRangeText(d.from, d.to)),
            ],
            const SizedBox(height: 16),
            SegmentedButton<MovieShape>(
              segments: const [
                ButtonSegment(
                  value: MovieShape.portrait,
                  icon: Icon(Icons.crop_portrait),
                  label: Text('Portrait'),
                ),
                ButtonSegment(
                  value: MovieShape.landscape,
                  icon: Icon(Icons.crop_landscape),
                  label: Text('Landscape'),
                ),
              ],
              selected: {_shape},
              onSelectionChanged: (s) => setState(() => _shape = s.first),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Keep sound'),
              subtitle: const Text(
                'Evened out so every clip plays at one level',
              ),
              value: _keepSound,
              onChanged: (v) => setState(() => _keepSound = v),
            ),
            const SizedBox(height: 8),
            ...lines,
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                icon: const Icon(Icons.movie_creation_outlined),
                label: const Text('Make movie'),
                onPressed: plan == null || count == 0 || _fetching > 0
                    ? null
                    : () => widget.onMake(
                        plan,
                        MovieRequest(
                          shape: _shape,
                          keepSound: _keepSound,
                          rangeText: movieRangeText(d.from, d.to),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
