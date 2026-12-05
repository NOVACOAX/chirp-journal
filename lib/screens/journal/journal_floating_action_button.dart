import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_speed_dial/flutter_speed_dial.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:path/path.dart' as path;
import 'package:permission_handler/permission_handler.dart';

class JournalFAB extends StatelessWidget {
  final JournalModel entry;
  const JournalFAB({
    super.key,
    required this.entry,
  });

  @override
  Widget build(BuildContext context) {
    return SpeedDial(
      icon: Icons.add,
      activeIcon: Icons.close,
      tooltip: 'Add media',
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      backgroundColor: Get.theme.colorScheme.tertiaryContainer,
      iconTheme:
          IconThemeData(color: Get.theme.colorScheme.onTertiaryContainer),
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
            label: 'Select video',
            labelBackgroundColor: Get.theme.colorScheme.surfaceContainerHighest,
            labelStyle:
                TextStyle(color: Get.theme.colorScheme.onSurfaceVariant),
            onTap: () async {
              var videoFiles = Rx<List<File?>>([]);
              videoFiles.value =
                  await AppFunctions().selectFiles(type: FileSelectType.video);
              var video =
                  videoFiles.value.isNotEmpty ? videoFiles.value.first : null;
              if (video != null) {
                String name =
                    'MA_VID-${DateTime.now().microsecondsSinceEpoch.toString()}${path.extension(video.path)}';
                var results = await AppFunctions().saveFile(
                  isOnline: false,
                  file: video,
                  name: name,
                  type: Filetype.video,
                );
                if (results != null) {
                  entry.videos = [...(entry.videos ?? []), name];
                  JournalEntriesController().saveEntriesToLocalStorage(entry);
                  Analytics.logAddMedia(type: FileSelectType.videoCapture);
                }
              }
            }),
        SpeedDialChild(
          label: 'Record audio',
          labelBackgroundColor: Get.theme.colorScheme.surfaceContainerHighest,
          labelStyle: TextStyle(color: Get.theme.colorScheme.onSurfaceVariant),
          onTap: () async {
            var audioFiles = Rx<List<File?>>([]);
            if (await AppFunctions()
                    .requestPermission(permissions: [Permission.microphone]) ==
                false) {
              return;
            }
            audioFiles.value = await AppFunctions()
                .selectFiles(type: FileSelectType.audioCapture);
            var audio =
                audioFiles.value.isNotEmpty ? audioFiles.value.first : null;
            if (audio == null) return;
            String name =
                'MA_AUD-${DateTime.now().microsecondsSinceEpoch.toString()}${path.extension(audio.path)}';
            var results = await AppFunctions().saveFile(
              isOnline: false,
              file: audio,
              name: name,
              type: Filetype.audio,
            );
            if (results == null) return;
            entry.audio = [...(entry.audio ?? []), name];
            JournalEntriesController().saveEntriesToLocalStorage(entry);
            Analytics.logAddMedia(type: FileSelectType.audioCapture);
          },
        ),
        SpeedDialChild(
          label: 'Take photo',
          labelBackgroundColor: Get.theme.colorScheme.surfaceContainerHighest,
          labelStyle: TextStyle(color: Get.theme.colorScheme.onSurfaceVariant),
          onTap: () async {
            var imageFiles = Rx<List<File?>>([]);
            imageFiles.value = await AppFunctions().selectFiles(
                type: FileSelectType.photoCapture, allowMultiple: false);
            var image =
                imageFiles.value.isNotEmpty ? imageFiles.value.first : null;
            if (image != null) {
              String name =
                  'MA_IMG-${DateTime.now().microsecondsSinceEpoch.toString()}${path.extension(image.path)}';
              var results = await AppFunctions().saveFile(
                isOnline: false,
                file: image,
                name: name,
                type: Filetype.image,
              );
              if (results != null) {
                entry.images = [...(entry.images ?? []), name];
                JournalEntriesController().saveEntriesToLocalStorage(entry);
                Analytics.logAddMedia(type: FileSelectType.photoCapture);
              }
            }
          },
        ),
        SpeedDialChild(
          label: 'Select photos',
          labelBackgroundColor: Get.theme.colorScheme.surfaceContainerHighest,
          labelStyle: TextStyle(color: Get.theme.colorScheme.onSurfaceVariant),
          onTap: () async {
            var mediaFiles = Rx<List<File?>>([]);
            mediaFiles.value = await AppFunctions()
                .selectFiles(type: FileSelectType.image, allowMultiple: true);
            var imageList = [];
            for (var media in mediaFiles.value) {
              String name =
                  'MA_IMG-${DateTime.now().microsecondsSinceEpoch.toString()}${path.extension(media!.path)}';
              var results = await AppFunctions().saveFile(
                isOnline: false,
                file: media,
                name: name,
                type: Filetype.image,
              );
              if (results != null) {
                imageList.add(name);
              }
            }
            if (imageList.isNotEmpty) {
              entry.images = [...(entry.images ?? []), ...imageList];
            }
            if (imageList.isNotEmpty) {
              JournalEntriesController().saveEntriesToLocalStorage(entry);
              Analytics.logAddMedia(type: FileSelectType.image);
            }
          },
        ),
      ],
    );
  }
}
