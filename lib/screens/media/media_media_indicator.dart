import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/audio_duration_widget.dart';
import 'package:chirp_journal/widgets/video_thumbnail_widget.dart';

class MediaIndicator extends StatelessWidget {
  final JournalModel entry;
  final bool isSelected;
  final BoxConstraints constraints;
  final String media;
  final String mediaType;

  const MediaIndicator({
    super.key,
    required this.entry,
    this.isSelected = false,
    required this.constraints,
    required this.media,
    required this.mediaType,
  });

  @override
  Widget build(BuildContext context) {
    // var mediaCount = (entry.audio?.length ?? 0) +
    //     (entry.images?.length ?? 0) +
    //     (entry.videos?.length ?? 0);
    ThumbnailWidget? videoThumb;
    Uri? uri;
    bool isUrl = false;
    var mediaPath = Rx<String?>(null);
    double size = constraints.maxWidth <= 600
        ? 600
        : constraints.maxWidth <= 800
            ? 800
            : 900;

    if (mediaType == 'image') {
      mediaPath.value = AppFunctions().getFilePath(
        type: Filetype.image,
        name: media,
      );
      uri = Uri.tryParse(mediaPath.value ?? '');
    } else if (mediaType == 'video') {
      mediaPath.value = AppFunctions().getFilePath(
        type: Filetype.video,
        name: media,
      );
      videoThumb = ThumbnailWidget(
        videoPath: mediaPath.value ?? '',
        height: size,
        aspectRatio: 1 / 1,
      );
      uri = Uri.tryParse(mediaPath.value ?? '');
    } else if (mediaType == 'audio') {
      mediaPath.value = AppFunctions().getFilePath(
        type: Filetype.audio,
        name: media,
      );
      uri = Uri.tryParse(mediaPath.value ?? '');
    }
    isUrl = uri != null && uri.hasScheme && uri.host.isNotEmpty;

    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Container(
        height: size,
        width: size,
        color: Get.theme.colorScheme.tertiaryContainer,
        child: Stack(
          children: [
            if (mediaType == 'image')
              SizedBox(
                width: size,
                height: size,
                child: isUrl
                    ? CachedNetworkImage(
                        imageUrl: mediaPath.value ?? '',
                        placeholder: (context, url) =>
                            const CircularProgressIndicator(),
                        errorWidget: (context, url, error) => Center(
                          child: Icon(
                            Icons.error,
                            color: Get.theme.colorScheme.onTertiaryContainer,
                            size: 30,
                          ),
                        ),
                        fit: BoxFit.cover,
                        memCacheHeight: size.toInt(),
                        memCacheWidth: size.toInt(),
                      )
                    : FutureBuilder<File>(
                        future: AppFunctions().resizeImage(
                            File(mediaPath.value ?? ''), size.toInt()),
                        builder: (context, snapshot) {
                          if (snapshot.connectionState ==
                                  ConnectionState.done &&
                              snapshot.hasData) {
                            return Image.file(
                              snapshot.data!,
                              fit: BoxFit.cover,
                            );
                          }
                          return const SizedBox(
                            width: 10,
                            height: 10,
                            child: Center(
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                              ),
                            ),
                          );
                        },
                      ),
              )
            else if (mediaType == 'video')
              Stack(
                children: [
                  SizedBox(
                    width: size,
                    height: size,
                    child: videoThumb ?? const SizedBox(),
                  ),
                  const Positioned(
                    top: 4,
                    right: 4,
                    child: Icon(Icons.movie, color: Colors.white, size: 20),
                  ),
                ],
              )
            else if (mediaType == 'audio')
              Stack(
                children: [
                  Positioned(
                    top: 4,
                    left: 4,
                    child: Icon(Icons.multitrack_audio,
                        size: 20,
                        color: Get.theme.colorScheme.onTertiaryContainer),
                  ),
                  Positioned(
                    top: 5,
                    right: 5,
                    child: AudioDurationWidget(
                      link: mediaPath.value ?? '',
                      decoration: Get.theme.textTheme.labelLarge!.copyWith(
                        color: Get.theme.colorScheme.onTertiaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            Positioned(
              bottom: 0,
              right: 0,
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      Colors.black,
                    ],
                    begin: Alignment(0.2, -0.3),
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(6.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        AppFunctions().formatFirebaseTimestamp(
                            Timestamp.fromDate(entry.timestamp!),
                            TimeFormatType.date),
                        style: Get.theme.textTheme.headlineLarge!.copyWith(
                          color: const Color.fromARGB(248, 255, 255, 255),
                          fontWeight: FontWeight.bold,
                          shadows: [
                            Shadow(
                              offset: const Offset(2.0, 2.0),
                              blurRadius: 3.0,
                              color: Colors.black.withValues(alpha: 0.5),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.timestamp!), TimeFormatType.month)} ${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.timestamp!), TimeFormatType.year)}',
                        style: Get.theme.textTheme.bodySmall!.copyWith(
                          color: const Color.fromARGB(248, 255, 255, 255),
                          shadows: [
                            Shadow(
                              offset: const Offset(2.0, 2.0),
                              blurRadius: 3.0,
                              color: Colors.black.withValues(alpha: 0.7),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            // if (mediaCount > 1)
            //   Positioned(
            //     top: 4,
            //     left: 4,
            //     child: Text(
            //       '$mediaCount',
            //       style: Get.theme.textTheme.bodyLarge!.copyWith(
            //         color: const Color.fromARGB(248, 255, 255, 255),
            //         shadows: [
            //           Shadow(
            //             offset: const Offset(2.0, 2.0),
            //             blurRadius: 3.0,
            //             color: Colors.black.withValues(alpha: 0.7),
            //           ),
            //         ],
            //       ),
            //     ),
            //   ),
            if (isSelected)
              Positioned(
                top: 0,
                right: 0,
                bottom: 0,
                left: 0,
                child: Container(
                  color: Get.theme.colorScheme.primary.withValues(alpha: 0.3),
                  child: Center(
                    child: Icon(
                      Icons.check,
                      size: 50,
                      color: Get.theme.colorScheme.onPrimaryContainer,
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
