import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/entry_media.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/services/places.dart';

class JournalFAB extends StatelessWidget {
  final JournalModel entry;
  const JournalFAB({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    return SpeedDial(
      icon: Icons.add,
      activeIcon: Icons.close,
      tooltip: 'Add media',
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: Get.theme.colorScheme.tertiaryContainer,
      iconTheme: IconThemeData(
        color: Get.theme.colorScheme.onTertiaryContainer,
      ),
      overlayOpacity: 0.5,
      spaceBetweenChildren: 8,
      spacing: 12,
      children: [
        // SpeedDialChild(
        //   label: 'Select audio',
        //   labelBackgroundColor: Get.theme.colorScheme.surfaceContainerHighest,
        //   labelStyle: TextStyle(color: Get.theme.colorScheme.onSurfaceVariant),
        //   onTap: () async {
        //     var audioFiles = Rx<List<File?>>([]);
        //     audioFiles.value =
        //         await AppFunctions().selectFiles(type: FileSelectType.audio);
        //     var audioList = [];
        //     for (var audio in audioFiles.value) {
        //       String name =
        //           'MA_AUD-${DateTime.now().microsecondsSinceEpoch.toString()}${path.extension(audio!.path)}';
        //       var results = await AppFunctions().saveFile(
        //         isOnline: false,
        //         file: audio,
        //         name: name,
        //         type: Filetype.audio,
        //       );
        //       if (results != null) {
        //         audioList.add(name);
        //       }
        //     }
        //     if (audioList.isNotEmpty) {
        //       entry.audio = [...(entry.audio ?? []), ...audioList];
        //       JournalEntriesController().saveEntriesToLocalStorage(entry);
        //       Analytics.logAddMedia(type: FileSelectType.audio);
        //     }
        //   },
        // ),
        SpeedDialChild(
          label: 'Record audio',
          labelBackgroundColor: Get.theme.colorScheme.surfaceContainerHighest,
          labelStyle: TextStyle(color: Get.theme.colorScheme.onSurfaceVariant),
          onTap: () => _add(FileSelectType.audioCapture),
        ),
        SpeedDialChild(
          label: 'Take photo',
          labelBackgroundColor: Get.theme.colorScheme.surfaceContainerHighest,
          labelStyle: TextStyle(color: Get.theme.colorScheme.onSurfaceVariant),
          onTap: () => _add(FileSelectType.photoCapture),
        ),
        SpeedDialChild(
          label: 'Select media',
          labelBackgroundColor: Get.theme.colorScheme.surfaceContainerHighest,
          labelStyle: TextStyle(color: Get.theme.colorScheme.onSurfaceVariant),
          onTap: _addFromLibrary,
        ),
      ],
    );
  }

  Future<void> _add(FileSelectType source) async =>
      // * A draft's (a rant's) files are tracked as they are saved.
      _attach([await captureMedia(source, entry: entry)]);

  Future<void> _addFromLibrary() async =>
      _attach(await captureLibraryMedia(entry: entry));

  Future<void> _attach(List<CapturedMedia> added) async {
    final media = [
      for (final m in added)
        if (!m.isEmpty) m,
    ];
    if (media.isEmpty) return;
    for (final m in media) {
      attachMedia(entry, m);
    }
    await JournalEntriesController.instance.saveEntriesToLocalStorage(entry);
    for (final m in media) {
      if (m.kind == Filetype.image) {
        unawaited(Places.instance.fillFromPhotos(entry, m.names));
      }
    }
  }
}
