import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/clips/clip_viewer_sheet.dart';
import 'package:chirp_journal/screens/settings/clip_settings.dart';
import 'package:chirp_journal/services/clips.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/video_native.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/clips/add_clip_sheet.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart' show DateFormat;

const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

String _key(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

String clipPath(JournalModel clip) =>
    '${appData.value.directory}/media/videos/${clip.videos!.first}';

/// `/clips`: One second a day. A month of days, each with its clip's first
/// frame; tap a day to add, watch, replace or delete its clip.
class ClipsScreen extends StatefulWidget {
  const ClipsScreen({
    super.key,
    this.now = DateTime.now,
    this.onAdd = showAddClipSheet,
    this.durationMs = _duration,
    this.thumbnailFor = _thumbnail,
    this.onMakeMovie,
  });

  final DateTime Function() now;

  /// Opens the add sheet for a day.
  final Future<bool> Function(DateTime day) onAdd;

  /// Length of a clip file (0 when it isn't on this phone yet).
  final Future<int> Function(String path) durationMs;

  /// A first-frame thumbnail for a clip file, or null.
  final Future<File?> Function(String path) thumbnailFor;

  /// Shows "Make a movie" when set.
  final VoidCallback? onMakeMovie;

  static Future<int> _duration(String path) async {
    if (!await File(path).exists()) return 0;
    try {
      return await VideoNative.durationMs(path);
    } catch (_) {
      return 0;
    }
  }

  static Future<File?> _thumbnail(String path) => AppFunctions()
      .generateThumbnail(videoPath: path, height: 240, aspectRatio: 1);

  @override
  State<ClipsScreen> createState() => _ClipsScreenState();
}

class _ClipsScreenState extends State<ClipsScreen> {
  late DateTime _month = _current;
  final _durations = <String, Future<int>>{};
  final _thumbs = <String, Future<File?>>{};

  DateTime get _today {
    final n = widget.now();
    return DateTime(n.year, n.month, n.day);
  }

  DateTime get _current => DateTime(_today.year, _today.month);

  DateTime _first(Iterable<JournalModel> clips) {
    var first = _current;
    for (final c in clips) {
      final t = c.timestamp?.toLocal();
      if (c.isDeleted || t == null) continue;
      final m = DateTime(t.year, t.month);
      if (m.isBefore(first)) first = m;
    }
    return first;
  }

  Future<int> _lengthOf(JournalModel clip) =>
      _durations.putIfAbsent(clip.videos!.first, () {
        return widget.durationMs(clipPath(clip));
      });

  Future<void> _tapDay(DateTime day, JournalModel? clip) async {
    if (day.isAfter(_today)) return;
    if (clip == null) {
      await widget.onAdd(day);
    } else {
      await showClipViewer(day, clip, onReplace: () => widget.onAdd(day));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('One second a day'),
        actions: [
          if (widget.onMakeMovie != null)
            TextButton.icon(
              onPressed: widget.onMakeMovie,
              icon: const Icon(Icons.movie_creation_outlined),
              label: const Text('Make a movie'),
            ),
          IconButton(
            tooltip: 'Clip length',
            icon: const Icon(Icons.tune),
            onPressed: () => Get.to(() => const ClipSettingsScreen()),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => widget.onAdd(_today),
        icon: const Icon(Icons.add),
        label: const Text('Today\'s second'),
      ),
      body: Obx(() {
        final clips = clipEntriesList.toList();
        final first = _first(clips);
        final month = _month.isBefore(first)
            ? first
            : (_month.isAfter(_current) ? _current : _month);
        final byDay = clipsByDay(
          clips,
          month,
          DateTime(month.year, month.month + 1, 0),
        );
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Previous month',
                    icon: const Icon(Icons.chevron_left),
                    onPressed: month.isAfter(first)
                        ? () => setState(
                            () =>
                                _month = DateTime(month.year, month.month - 1),
                          )
                        : null,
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
                    onPressed: month.isBefore(_current)
                        ? () => setState(
                            () =>
                                _month = DateTime(month.year, month.month + 1),
                          )
                        : null,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    spacing: 4,
                    children: [
                      for (final l in _letters)
                        Expanded(
                          child: Text(
                            l,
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
              _grid(theme, month, byDay),
              const SizedBox(height: 16),
              FutureBuilder<List<int>>(
                future: Future.wait(byDay.values.map(_lengthOf)),
                builder: (context, snap) {
                  final ms = snap.data?.fold<int>(0, (a, b) => a + b) ?? 0;
                  final seconds = (ms / 1000).round();
                  return Text(
                    '${secondsText(seconds)} this month',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  );
                },
              ),
            ],
          ),
        );
      }),
    );
  }

  Widget _grid(
    ThemeData theme,
    DateTime month,
    Map<DateTime, JournalModel> byDay,
  ) {
    final days = DateTime(month.year, month.month + 1, 0).day;
    final blanks = month.weekday - 1;
    return GridView.count(
      crossAxisCount: 7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 4,
      crossAxisSpacing: 4,
      children: [
        for (var i = 0; i < blanks; i++) const SizedBox.shrink(),
        for (var d = 1; d <= days; d++)
          _cell(
            theme,
            DateTime(month.year, month.month, d),
            byDay[DateTime(month.year, month.month, d)],
          ),
      ],
    );
  }

  Widget _cell(ThemeData theme, DateTime day, JournalModel? clip) {
    final scheme = theme.colorScheme;
    final future = day.isAfter(_today);
    final today = day == _today;
    final number = Text(
      '${day.day}',
      style: theme.textTheme.bodyMedium?.copyWith(
        color: future
            ? scheme.onSurface.withValues(alpha: 0.38)
            : scheme.onSurface,
        fontWeight: today ? FontWeight.w700 : null,
      ),
    );
    Widget child;
    if (clip != null) {
      final path = clipPath(clip);
      child = ClipRRect(
        key: ValueKey('clip-${_key(day)}'),
        borderRadius: BorderRadius.circular(8),
        child: Stack(
          fit: StackFit.expand,
          children: [
            FutureBuilder<File?>(
              future: _thumbs.putIfAbsent(
                path,
                () => widget.thumbnailFor(path),
              ),
              builder: (context, snap) => snap.data == null
                  ? ColoredBox(color: scheme.primaryContainer)
                  : Image.file(snap.data!, fit: BoxFit.cover),
            ),
            Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.all(3),
                child: Text(
                  '${day.day}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    shadows: const [Shadow(blurRadius: 3)],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      child = DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: today ? Border.all(color: scheme.primary, width: 2) : null,
        ),
        child: Center(child: number),
      );
    }
    return Semantics(
      button: !future,
      label:
          DateFormat('d MMMM').format(day) +
          (clip != null ? ', has a clip' : (future ? '' : ', no clip')),
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('day-${_key(day)}'),
        borderRadius: BorderRadius.circular(8),
        onTap: future ? null : () => _tapDay(day, clip),
        child: child,
      ),
    );
  }
}
