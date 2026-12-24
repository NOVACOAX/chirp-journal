import 'dart:io';
import 'dart:typed_data';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/clips/trim_screen.dart';
import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/services/quick_camera.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:get_thumbnail_video/index.dart';
import 'package:get_thumbnail_video/video_thumbnail.dart';
import 'package:image_picker/image_picker.dart';

enum _ClipSource { record, gallery, entries }

/// Videos in [day]'s entries (not private ones: this sheet shows outside
/// the Private screen), as paths.
List<String> entryVideosOn(DateTime day, Iterable<JournalModel> entries) {
  final dir = appData.value.directory;
  if (dir == null) return const [];
  return [
    for (final e in entries)
      if (!e.isDeleted &&
          !e.isClip &&
          !e.isPrivate &&
          e.timestamp != null &&
          _sameDay(e.timestamp!.toLocal(), day))
        for (final v in e.videos ?? const <String>[]) '$dir/media/videos/$v',
  ];
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Record, Choose from gallery, or From this day's entries, then the trim
/// screen. Completes true when a clip was saved for [day].
Future<bool> showAddClipSheet(DateTime day) async {
  final context = Get.context;
  if (context == null) return false;
  final fromEntries = entryVideosOn(day, journalEntriesList);
  final source = await showModalBottomSheet<_ClipSource>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.videocam_outlined),
            title: const Text('Record'),
            onTap: () => Navigator.of(context).pop(_ClipSource.record),
          ),
          ListTile(
            leading: const Icon(Icons.video_library_outlined),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.of(context).pop(_ClipSource.gallery),
          ),
          if (fromEntries.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.auto_stories_outlined),
              title: const Text('From this day\'s entries'),
              onTap: () => Navigator.of(context).pop(_ClipSource.entries),
            ),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
  if (source == null) return false;

  String? path;
  var temp = false;
  switch (source) {
    case _ClipSource.record || _ClipSource.gallery:
      final picked = await ExternalActivity.run(
        () => source == _ClipSource.record
            ? QuickCamera.video(maxDuration: const Duration(seconds: 10))
            : ImagePicker().pickVideo(
                source: ImageSource.gallery,
                maxDuration: const Duration(seconds: 10),
              ),
      );
      path = picked?.path;
      temp = true;
    case _ClipSource.entries:
      path = fromEntries.length == 1
          ? fromEntries.single
          : await _pickEntryVideo(fromEntries);
  }
  if (path == null) return false;
  final saved = await Get.to<bool>(
    () => TrimScreen(source: path!, day: day, deleteSource: temp),
    fullscreenDialog: true,
  );
  return saved ?? false;
}

Future<String?> _pickEntryVideo(List<String> paths) {
  final context = Get.context!;
  return showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final p in paths)
              InkWell(
                onTap: () => Navigator.of(context).pop(p),
                borderRadius: BorderRadius.circular(8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: SizedBox.square(
                    dimension: 96,
                    child: FutureBuilder<Uint8List>(
                      future: File(p).exists().then(
                        (ok) => ok
                            ? VideoThumbnail.thumbnailData(
                                video: p,
                                imageFormat: ImageFormat.JPEG,
                                maxHeight: 192,
                                quality: 60,
                              )
                            : Uint8List(0),
                      ),
                      builder: (context, snap) {
                        final data = snap.data;
                        if (data == null || data.isEmpty) {
                          return ColoredBox(
                            color: Theme.of(
                              context,
                            ).colorScheme.surfaceContainerHighest,
                            child: const Icon(Icons.videocam_outlined),
                          );
                        }
                        return Image.memory(data, fit: BoxFit.cover);
                      },
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
