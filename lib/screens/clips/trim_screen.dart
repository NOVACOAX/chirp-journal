import 'dart:async';
import 'dart:io';

import 'package:chirp_journal/services/clip_service.dart';
import 'package:chirp_journal/services/clips.dart';
import 'package:chirp_journal/services/video_native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get_thumbnail_video/index.dart';
import 'package:get_thumbnail_video/video_thumbnail.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';

/// Where the clip may start so that [lengthMs] fits inside [sourceMs].
int clampStart(int startMs, {required int lengthMs, required int sourceMs}) {
  final last = sourceMs - lengthMs;
  if (last <= 0) return 0;
  return startMs.clamp(0, last);
}

/// The strip of frames with the clip's window on it. Drag the window, or
/// tap the strip, to move where the clip starts.
class TrimWindow extends StatefulWidget {
  const TrimWindow({
    super.key,
    required this.sourceMs,
    required this.lengthMs,
    required this.startMs,
    required this.thumbnails,
    required this.onChanged,
  });

  final int sourceMs;
  final int lengthMs;
  final int startMs;
  final List<Uint8List?> thumbnails;
  final ValueChanged<int> onChanged;

  @override
  State<TrimWindow> createState() => _TrimWindowState();
}

class _TrimWindowState extends State<TrimWindow> {
  double _dragMs = 0;
  late int _start = widget.startMs;

  @override
  void didUpdateWidget(TrimWindow old) {
    super.didUpdateWidget(old);
    _start = widget.startMs;
  }

  void _set(int ms) {
    final next = clampStart(
      ms,
      lengthMs: widget.lengthMs,
      sourceMs: widget.sourceMs,
    );
    if (next == _start) return;
    setState(() => _start = next);
    widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final msPerPx = widget.sourceMs / width;
        final windowWidth =
            (widget.lengthMs / widget.sourceMs).clamp(0.0, 1.0) * width;
        final left = _start / msPerPx;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) =>
              _set(((d.localPosition.dx - windowWidth / 2) * msPerPx).round()),
          child: SizedBox(
            height: 64,
            child: Stack(
              children: [
                Positioned.fill(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Row(
                      children: [
                        for (final t in widget.thumbnails)
                          Expanded(
                            child: t == null
                                ? ColoredBox(
                                    color: scheme.surfaceContainerHighest,
                                  )
                                : Image.memory(
                                    t,
                                    fit: BoxFit.cover,
                                    height: 64,
                                    gaplessPlayback: true,
                                  ),
                          ),
                        if (widget.thumbnails.isEmpty)
                          Expanded(
                            child: ColoredBox(
                              color: scheme.surfaceContainerHighest,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  left: left,
                  width: windowWidth,
                  top: 0,
                  bottom: 0,
                  child: GestureDetector(
                    key: const ValueKey('trim-window'),
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: (_) => _dragMs = _start.toDouble(),
                    onHorizontalDragUpdate: (d) {
                      _dragMs += d.delta.dx * msPerPx;
                      _set(_dragMs.round());
                    },
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: scheme.primary, width: 3),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Picks which part of [source] becomes [day]'s clip, then saves it.
/// [deleteSource] removes [source] afterwards (a picker's or camera's temp
/// copy; never an entry's own video). Pops true once saved.
class TrimScreen extends StatefulWidget {
  const TrimScreen({
    super.key,
    required this.source,
    required this.day,
    this.deleteSource = false,
  });

  final String source;
  final DateTime day;
  final bool deleteSource;

  @override
  State<TrimScreen> createState() => _TrimScreenState();
}

class _TrimScreenState extends State<TrimScreen> {
  late final VideoPlayerController _video = VideoPlayerController.file(
    File(widget.source),
  );
  int _sourceMs = 0;
  int _lengthMs = 0;
  int _startMs = 0;
  bool _muted = false;
  bool _saving = false;
  List<Uint8List?> _thumbs = const [];

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      await _video.initialize();
    } catch (_) {
      _fail('Couldn\'t open that video.');
      return;
    }
    final ms = _video.value.duration.inMilliseconds;
    final length = clipLengthMs(ms, ClipSettings.clipSeconds);
    if (length == 0) {
      _fail('That video is shorter than a second.');
      return;
    }
    _video.addListener(_loop);
    await _video.setLooping(false);
    await _video.play();
    if (!mounted) return;
    setState(() {
      _sourceMs = ms;
      _lengthMs = length;
    });
    _loadThumbs(ms);
  }

  Future<void> _loadThumbs(int ms) async {
    const count = 8;
    final thumbs = List<Uint8List?>.filled(count, null);
    setState(() => _thumbs = thumbs);
    for (var i = 0; i < count; i++) {
      try {
        thumbs[i] = await VideoThumbnail.thumbnailData(
          video: widget.source,
          imageFormat: ImageFormat.JPEG,
          maxHeight: 96,
          timeMs: (ms * (i + 0.5) / count).round(),
          quality: 60,
        );
      } catch (_) {}
      if (!mounted) return;
      setState(() => _thumbs = List.of(thumbs));
    }
  }

  /// Plays only the window, over and over.
  void _loop() {
    final pos = _video.value.position.inMilliseconds;
    if (_lengthMs > 0 &&
        (pos >= _startMs + _lengthMs ||
            pos < _startMs - 100 ||
            !_video.value.isPlaying)) {
      _video.seekTo(Duration(milliseconds: _startMs));
      if (!_video.value.isPlaying) _video.play();
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(message)));
    Navigator.of(context).pop(false);
  }

  Future<void> _save() async {
    if (_saving || _lengthMs == 0) return;
    setState(() => _saving = true);
    await _video.pause();
    final dir = await getTemporaryDirectory();
    final dst =
        '${dir.path}/clip_trim_${DateTime.now().millisecondsSinceEpoch}.mp4';
    try {
      await VideoNative.trim(
        src: widget.source,
        startMs: _startMs,
        lengthMs: _lengthMs,
        dst: dst,
      );
      await ClipService.instance.saveClip(widget.day, dst);
      if (mounted) Navigator.of(context).pop(true);
    } on PlatformException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            e.code == 'too_short'
                ? 'That video is shorter than a second.'
                : 'Couldn\'t save that clip. Try another part or video.',
          ),
        ),
      );
      _video.play();
    }
  }

  @override
  void dispose() {
    _video.removeListener(_loop);
    _video.dispose();
    if (widget.deleteSource) {
      File(widget.source).delete().catchError((_) => File(widget.source));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today =
        widget.day.year == now.year &&
        widget.day.month == now.month &&
        widget.day.day == now.day;
    final ready = _lengthMs > 0;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(
          today
              ? 'Today\'s second'
              : DateFormat('d MMM yyyy').format(widget.day),
        ),
        actions: [
          IconButton(
            tooltip: _muted ? 'Sound on' : 'Sound off',
            onPressed: ready
                ? () {
                    setState(() => _muted = !_muted);
                    _video.setVolume(_muted ? 0 : 1);
                  }
                : null,
            icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: ready
                    ? AspectRatio(
                        aspectRatio: _video.value.aspectRatio,
                        child: VideoPlayer(_video),
                      )
                    : const CircularProgressIndicator(),
              ),
            ),
            if (ready)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                child: TrimWindow(
                  sourceMs: _sourceMs,
                  lengthMs: _lengthMs,
                  startMs: _startMs,
                  thumbnails: _thumbs,
                  onChanged: (ms) {
                    setState(() => _startMs = ms);
                    _video.seekTo(Duration(milliseconds: ms));
                  },
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white,
                      ),
                      onPressed: _saving
                          ? null
                          : () => Navigator.of(context).pop(false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: ready && !_saving ? _save : null,
                      child: _saving
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Save'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
