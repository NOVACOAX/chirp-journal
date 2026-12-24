import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as path;
import 'package:permission_handler/permission_handler.dart';

/// Media picked or recorded for an entry and already copied into app storage.
class CapturedMedia {
  const CapturedMedia(this.kind, this.names);

  final Filetype kind;

  /// File names (not paths), as stored on [JournalModel].
  final List<String> names;

  bool get isEmpty => names.isEmpty;
}

/// Opens the picker, camera or recorder for [source] and saves the result
/// for [entry] (null when the entry doesn't exist yet).
/// Returns an empty [CapturedMedia] if the user cancels or denies access.
///
/// Supported: [FileSelectType.photoCapture], [FileSelectType.image]
/// (several photos), [FileSelectType.video] and
/// [FileSelectType.audioCapture].
Future<CapturedMedia> captureMedia(
  FileSelectType source, {
  JournalModel? entry,
}) async {
  if (source == FileSelectType.audioCapture &&
      !await AppFunctions().requestPermission(
        permissions: [Permission.microphone],
      )) {
    return CapturedMedia(_kindOf(source).kind, const []);
  }

  final started = DateTime.now();
  // * The camera, picker and cropper send the app to the background; the
  // * Private screen mustn't lock under an entry opened from it.
  final List<File?> files = await ExternalActivity.run(
    () => AppFunctions().selectFiles(
      type: source,
      allowMultiple: source == FileSelectType.image,
    ),
  );
  return savePickedFiles(files, source, entry: entry, pickedSince: started);
}

/// Opens the photo and video picker (as many as the writer likes) and saves
/// what was chosen for [entry]: the photos, then the videos. Empty if the
/// user cancels.
Future<List<CapturedMedia>> captureLibraryMedia({JournalModel? entry}) async {
  final started = DateTime.now();
  final files = await ExternalActivity.run(
    () => AppFunctions().selectFiles(type: FileSelectType.media),
  );
  return saveLibraryFiles(files, entry: entry, pickedSince: started);
}

/// Saves a mix of photos and videos, each as its own kind.
@visibleForTesting
Future<List<CapturedMedia>> saveLibraryFiles(
  List<File?> files, {
  JournalModel? entry,
  required DateTime pickedSince,
}) async {
  final photos = <File>[];
  final videos = <File>[];
  for (final file in files.nonNulls) {
    (isVideoFile(file.path) ? videos : photos).add(file);
  }
  final batches = [
    if (photos.isNotEmpty) (FileSelectType.image, photos),
    if (videos.isNotEmpty) (FileSelectType.video, videos),
  ];
  final saved = <CapturedMedia>[];
  for (final (i, (source, batch)) in batches.indexed) {
    final media = await savePickedFiles(
      batch,
      source,
      entry: entry,
      // * Only once everything is saved: this deletes the picker's copies,
      // * the next batch's too.
      pickedSince: i == batches.length - 1 ? pickedSince : null,
    );
    if (!media.isEmpty) saved.add(media);
  }
  return saved;
}

/// Copies [files], picked or recorded for [source], into app storage for
/// [entry], and deletes the temporary copies they came from. A draft's
/// (a rant's) files are tracked before they are copied, and the picker's
/// other copies made since [pickedSince] are deleted too, so letting it go
/// leaves nothing behind. Nothing reaches analytics while a draft is open
/// (see [Analytics]).
Future<CapturedMedia> savePickedFiles(
  List<File?> files,
  FileSelectType source, {
  JournalModel? entry,
  DateTime? pickedSince,
}) async {
  final (:kind, :prefix) = _kindOf(source);
  final id = entry?.id;
  final draft = id != null && DraftEntries.isDraft(id);
  final names = <String>[];
  for (final file in files) {
    if (file == null) continue;
    final name =
        '$prefix-${DateTime.now().microsecondsSinceEpoch}'
        '${path.extension(file.path)}';
    // * Before the copy: a kill in between leaves a name the start-up
    // * sweep cleans up, never an untracked file.
    await DraftEntries.trackIfDraft(entry, kind, [name]);
    final saved = await AppFunctions().saveFile(
      isOnline: false,
      file: file,
      name: name,
      type: kind,
    );
    if (saved == null) continue;
    names.add(name);
    await AppFunctions().deleteTempCopy(file);
  }
  if (draft && pickedSince != null) {
    await AppFunctions().deletePickerCopies(since: pickedSince);
  }
  if (names.isNotEmpty) Analytics.logAddMedia(type: source);
  return CapturedMedia(kind, names);
}

({Filetype kind, String prefix}) _kindOf(FileSelectType source) =>
    switch (source) {
      FileSelectType.video ||
      FileSelectType.videoCapture => (kind: Filetype.video, prefix: 'MA_VID'),
      FileSelectType.audio ||
      FileSelectType.audioCapture => (kind: Filetype.audio, prefix: 'MA_AUD'),
      _ => (kind: Filetype.image, prefix: 'MA_IMG'),
    };

/// Appends [media] to the matching list on [entry]. Doesn't save.
void attachMedia(JournalModel entry, CapturedMedia media) {
  switch (media.kind) {
    case Filetype.image:
      entry.images = [...(entry.images ?? []), ...media.names];
    case Filetype.video:
      entry.videos = [...(entry.videos ?? []), ...media.names];
    case Filetype.audio:
      entry.audio = [...(entry.audio ?? []), ...media.names];
    case Filetype.doc:
      break;
  }
}
