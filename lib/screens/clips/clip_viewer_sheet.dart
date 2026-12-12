import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/clips/clips_screen.dart';
import 'package:chirp_journal/services/clip_service.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:video_player/video_player.dart';

/// Plays [day]'s [clip] on a loop, with Replace and Delete.
Future<void> showClipViewer(
  DateTime day,
  JournalModel clip, {
  required Future<bool> Function() onReplace,
}) async {
  final context = Get.context;
  if (context == null) return;
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => _ClipViewer(day: day, path: clipPath(clip)),
  );
  if (action == 'replace') {
    await onReplace();
  } else if (action == 'delete') {
    final sure = await showDialog<bool>(
      context: Get.context!,
      builder: (context) => AlertDialog(
        title: const Text('Delete this clip?'),
        content: Text(
          'The clip for ${DateFormat('d MMMM yyyy').format(day)} will be '
          'deleted from all your devices.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure ?? false) await ClipService.instance.deleteClip(day);
  }
}

class _ClipViewer extends StatefulWidget {
  const _ClipViewer({required this.day, required this.path});

  final DateTime day;
  final String path;

  @override
  State<_ClipViewer> createState() => _ClipViewerState();
}

class _ClipViewerState extends State<_ClipViewer> {
  late final VideoPlayerController _video = VideoPlayerController.file(
    File(widget.path),
  );
  bool _ready = false;
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    if (!await File(widget.path).exists()) {
      if (mounted) setState(() => _missing = true);
      return;
    }
    try {
      await _video.initialize();
      await _video.setLooping(true);
      await _video.play();
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      if (mounted) setState(() => _missing = true);
    }
  }

  @override
  void dispose() {
    _video.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = MediaQuery.sizeOf(context).height * 0.55;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              DateFormat('EEEE d MMMM yyyy').format(widget.day),
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: height,
              child: Center(
                child: _missing
                    ? const Text(
                        'This clip isn\'t on this phone yet. It will '
                        'arrive with the next sync.',
                        textAlign: TextAlign.center,
                      )
                    : _ready
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: AspectRatio(
                          aspectRatio: _video.value.aspectRatio,
                          child: VideoPlayer(_video),
                        ),
                      )
                    : const CircularProgressIndicator(),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).pop('delete'),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Delete'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(context).pop('replace'),
                    icon: const Icon(Icons.swap_horiz),
                    label: const Text('Replace'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
