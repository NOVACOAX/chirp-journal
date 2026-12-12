import 'dart:async';
import 'dart:io';

import 'package:chirp_journal/screens/clips/movie_preview_screen.dart';
import 'package:chirp_journal/services/movie_plan.dart';
import 'package:chirp_journal/services/video_native.dart';
import 'package:chirp_journal/widgets/clips/movie_overlays.dart';
import 'package:chirp_journal/widgets/clips/movie_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path_provider/path_provider.dart';

class _Cancelled implements Exception {}

/// Makes the movie for [plan] under a progress dialog, then opens the
/// preview. Dates, the outro and the movie go in the cache; the preview
/// deletes them when it closes.
Future<void> makeMovie(MoviePlan plan, MovieRequest request) async {
  final context = Get.context;
  if (context == null) return;
  final brightness = Theme.of(context).brightness;
  final progress = ValueNotifier<double>(0);
  final phase = ValueNotifier<String>('Getting ready…');
  var cancelled = false;
  var native = false;

  final dialog = showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Making your movie'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ValueListenableBuilder(
              valueListenable: phase,
              builder: (_, text, _) => Text(text),
            ),
            const SizedBox(height: 16),
            ValueListenableBuilder(
              valueListenable: progress,
              builder: (_, value, _) => LinearProgressIndicator(value: value),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () {
              cancelled = true;
              if (native) VideoNative.cancel();
              Navigator.of(context).pop();
            },
            child: const Text('Cancel'),
          ),
        ],
      ),
    ),
  );

  final tmp = await getTemporaryDirectory();
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final work = Directory('${tmp.path}/movie_work_$stamp');
  final dst = '${tmp.path}/chirp_movie_$stamp.mp4';
  StreamSubscription<double>? sub;
  try {
    await loadMovieFont();
    final w = request.shape.width, h = request.shape.height;
    final frame = Size(w.toDouble(), h.toDouble());
    final outroDir = Directory('${work.path}/outro');
    await outroDir.create(recursive: true);

    // * Dates and sound levels: the first 20%.
    final clips =
        <
          ({
            String path,
            String labelPng,
            int labelX,
            int labelY,
            double gainDb,
          })
        >[];
    for (final (i, c) in plan.clips.indexed) {
      if (cancelled) throw _Cancelled();
      final size = await VideoNative.videoSize(c.path);
      final picture = size == null
          ? Offset.zero & frame
          : fittedPicture(size.width, size.height, w, h);
      // * Only the date's own box is drawn; the native side places it.
      final box = movieDateLabelBox(c.day, picture.size);
      final png = await renderToPng(
        MovieCroppedLabelPainter(day: c.day, picture: picture.size, box: box),
        box.size,
      );
      final label = '${work.path}/label_$i.png';
      await File(label).writeAsBytes(png);
      var gain = 0.0;
      if (request.keepSound) {
        try {
          final level = await VideoNative.audioLevel(c.path);
          if (level != null) {
            gain = clipGainDb(rmsDb: level.rmsDb, peakDb: level.peakDb);
          }
        } catch (e) {
          if (kDebugMode) print('Sound level failed: $e');
        }
      }
      clips.add((
        path: c.path,
        labelPng: label,
        labelX: (picture.left + box.left).round(),
        labelY: (picture.top + box.top).round(),
        gainDb: gain,
      ));
      progress.value = 0.2 * (i + 1) / plan.clips.length;
    }

    // * Outro frames: the next 20%. Frames after the last fade are the
    // * same picture, so they're copied, not drawn again.
    phase.value = 'Drawing the ending…';
    final frames = outroLength.inMilliseconds * outroFps ~/ 1000;
    final seconds = (plan.clipsLength.inMilliseconds / 1000).round();
    Uint8List? still;
    for (var f = 0; f < frames; f++) {
      if (cancelled) throw _Cancelled();
      final t = frames == 1 ? 1.0 : f / (frames - 1);
      final file = File('${outroDir.path}/${f.toString().padLeft(4, '0')}.png');
      if (t > 0.66 && still != null) {
        await file.writeAsBytes(still);
      } else {
        final png = await renderToPng(
          MovieOutroPainter(
            rangeText: request.rangeText,
            seconds: seconds,
            brightness: brightness,
            t: t,
          ),
          frame,
        );
        if (t > 0.66) still = png;
        await file.writeAsBytes(png);
      }
      progress.value = 0.2 + 0.2 * (f + 1) / frames;
    }

    // * Joining: the rest.
    if (cancelled) throw _Cancelled();
    phase.value =
        'Joining ${plan.clips.length} '
        '${plan.clips.length == 1 ? 'clip' : 'clips'}…';
    sub = VideoNative.progress.listen((p) => progress.value = 0.4 + 0.6 * p);
    native = true;
    await VideoNative.makeMovie(
      clips: clips,
      outroFramesDir: outroDir.path,
      width: w,
      height: h,
      keepSound: request.keepSound,
      dst: dst,
    );
    native = false;
    if (cancelled) throw _Cancelled();
    if (Get.context?.mounted ?? false) Navigator.of(Get.context!).pop();
    await dialog;
    await Get.to(() => MoviePreviewScreen(path: dst, workDir: work.path));
  } catch (e) {
    final wasCancel =
        cancelled ||
        e is _Cancelled ||
        (e is PlatformException && e.code == 'cancelled');
    if (!cancelled && (Get.context?.mounted ?? false)) {
      Navigator.of(Get.context!).pop();
    }
    await _delete(work, dst);
    if (!wasCancel) {
      if (kDebugMode) print('Movie failed: $e');
      final c = Get.context;
      if (c != null && c.mounted) {
        ScaffoldMessenger.maybeOf(c)?.showSnackBar(
          const SnackBar(content: Text("Couldn't make the movie.")),
        );
      }
    }
  } finally {
    await sub?.cancel();
    progress.dispose();
    phase.dispose();
  }
}

Future<void> _delete(Directory work, String dst) async {
  try {
    if (await work.exists()) await work.delete(recursive: true);
    final f = File(dst);
    if (await f.exists()) await f.delete();
  } catch (_) {}
}

/// Deletes a finished movie and its work folder.
Future<void> deleteMovieFiles(String path, String workDir) =>
    _delete(Directory(workDir), path);
