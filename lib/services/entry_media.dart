import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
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

/// Opens the picker, camera or recorder for [source] and saves the result.
/// Returns an empty [CapturedMedia] if the user cancels or denies access.
///
/// Supported: [FileSelectType.photoCapture], [FileSelectType.image]
/// (several photos), [FileSelectType.video] and
/// [FileSelectType.audioCapture].
Future<CapturedMedia> captureMedia(FileSelectType source) async {
  final (Filetype kind, String prefix) = switch (source) {
    FileSelectType.video ||
    FileSelectType.videoCapture => (Filetype.video, 'MA_VID'),
    FileSelectType.audio ||
    FileSelectType.audioCapture => (Filetype.audio, 'MA_AUD'),
    _ => (Filetype.image, 'MA_IMG'),
  };

  if (source == FileSelectType.audioCapture &&
      !await AppFunctions().requestPermission(
        permissions: [Permission.microphone],
      )) {
    return CapturedMedia(kind, const []);
  }

  final List<File?> files = await AppFunctions().selectFiles(
    type: source,
    allowMultiple: source == FileSelectType.image,
  );

  final names = <String>[];
  for (final file in files) {
    if (file == null) continue;
    final name =
        '$prefix-${DateTime.now().microsecondsSinceEpoch}'
        '${path.extension(file.path)}';
    final saved = await AppFunctions().saveFile(
      isOnline: false,
      file: file,
      name: name,
      type: kind,
    );
    if (saved != null) names.add(name);
  }
  if (names.isNotEmpty) Analytics.logAddMedia(type: source);
  return CapturedMedia(kind, names);
}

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
