import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/audio_duration_widget.dart';
import 'package:chirp_journal/widgets/video_thumbnail_widget.dart';

class JournalCarousel extends StatefulWidget {
  final String journalId;
  final bool isTwoPane;
  final double height;
  final String title;
  const JournalCarousel({
    super.key,
    required this.journalId,
    this.isTwoPane = false,
    this.height = 200,
    this.title = 'Entry Media',
  });

  @override
  State<JournalCarousel> createState() => _JournalCarouselState();
}

class _JournalCarouselState extends State<JournalCarousel> {
  final RxList<Map<String, dynamic>> mediaItems = RxList<Map<String, dynamic>>(
    [],
  );
  late Worker _journalEntriesListener;
  @override
  void initState() {
    super.initState();
    _updateMediaItems();
    // * Listen for updates to the journal entries.
    // * Set up a listener for _journalEntriesList with specific condition
    _journalEntriesListener = ever(journalEntriesList, (_) {
      if (_hasMediaListChanged(oldMediaLength: mediaItems.length)) {
        _updateMediaItems();
      }
    });
    ever(journalEntriesList, (_) => _updateMediaItems());
  }

  @override
  void dispose() {
    _journalEntriesListener.dispose();
    super.dispose();
  }

  void _updateMediaItems() {
    final JournalModel? entry = journalEntriesList.firstWhereOrNull(
      (e) => e.id == widget.journalId,
    );
    if (entry == null) return;
    List<Map<String, dynamic>> items = [];
    // * Process images.
    if (entry.images != null) {
      for (String image in entry.images!) {
        String path =
            AppFunctions().getFilePath(type: Filetype.image, name: image) ??
            image;
        items.add({
          'type': MediaType.image,
          'path': path,
          'entryId': widget.journalId,
        });
      }
    }
    // * Process videos.
    if (entry.videos != null) {
      for (String video in entry.videos!) {
        String path =
            AppFunctions().getFilePath(type: Filetype.video, name: video) ??
            video;
        items.add({
          'type': MediaType.video,
          'path': path,
          'entryId': widget.journalId,
        });
      }
    }
    // * Process audio.
    if (entry.audio != null) {
      for (String audio in entry.audio!) {
        String path =
            AppFunctions().getFilePath(type: Filetype.audio, name: audio) ??
            audio;
        items.add({
          'type': MediaType.audio,
          'path': path,
          'entryId': widget.journalId,
        });
      }
    }
    mediaItems.value = items;
  }

  bool _hasMediaListChanged({int? oldMediaLength}) {
    final entry = journalEntriesList.firstWhereOrNull(
      (element) => element.id == widget.journalId,
    );
    if (entry == null) {
      return false;
    }

    final List? currentImages = entry.images;
    final List? currentVideos = entry.videos;
    final List? currentAudio = entry.audio;

    final currentEntryLength =
        (currentImages?.length ?? 0) +
        (currentVideos?.length ?? 0) +
        (currentAudio?.length ?? 0);

    return currentEntryLength == oldMediaLength;
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (mediaItems.isEmpty) {
        return const Center(child: Text('No media available'));
      }
      return LayoutBuilder(
        builder: (context, constraints) {
          List<int> flexWeights = [3, 2, 1];
          if (constraints.maxWidth > 600) {
            int additionalThrees = ((constraints.maxWidth - 600) / 200).floor();
            flexWeights = List<int>.generate(additionalThrees + 3, (index) => 3)
              ..addAll([2, 1]);
          }
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: widget.height),
            child: CarouselView.weighted(
              padding: const EdgeInsets.symmetric(horizontal: 8.0),
              flexWeights: !widget.isTwoPane
                  ? const <int>[3, 2, 1]
                  : flexWeights,
              onTap: (int index) {
                Get.toNamed(
                  RouteClass.mediaCarousel,
                  arguments: {
                    'mediaList': mediaItems,
                    'title': widget.title,
                    'startAt': index,
                  },
                );
              },
              children: mediaItems.map((entry) {
                final MediaType mediaType = entry['type'];
                final String mediaPath = entry['path'];
                final uri = Uri.tryParse(mediaPath);
                final isUrl =
                    uri != null && uri.hasScheme && uri.host.isNotEmpty;
                ThumbnailWidget? videoThumb;
                if (mediaType == MediaType.video) {
                  videoThumb = ThumbnailWidget(
                    videoPath: mediaPath,
                    height: widget.height,
                    aspectRatio: 1 / 1,
                  );
                }
                if (mediaType == MediaType.image) {
                  return Center(
                    child: isUrl
                        ? CachedNetworkImage(
                            imageUrl: mediaPath,
                            placeholder: (context, url) =>
                                const CircularProgressIndicator(),
                            errorWidget: (context, url, error) => Center(
                              child: Icon(
                                Icons.error,
                                color:
                                    Get.theme.colorScheme.onTertiaryContainer,
                              ),
                            ),
                            fit: BoxFit.cover,
                            width: double.infinity,
                            height: double.infinity,
                          )
                        : Image.file(
                            File(mediaPath),
                            fit: BoxFit.cover,
                            width: double.infinity,
                            height: double.infinity,
                          ),
                  );
                } else if (mediaType == MediaType.video) {
                  return Stack(
                    alignment: AlignmentDirectional.center,
                    children: [
                      SizedBox(
                        width: double.infinity,
                        height: double.infinity,
                        child: videoThumb,
                      ),
                      const Align(
                        child: Padding(
                          padding: EdgeInsets.all(4.0),
                          child: ClipRect(
                            child: Center(
                              child: Icon(
                                Icons.play_arrow,
                                color: Colors.white,
                                size: 36,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                } else if (mediaType == MediaType.audio) {
                  return Container(
                    color: Get.theme.colorScheme.tertiaryContainer,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(4.0),
                        child: ClipRect(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            spacing: 4.0,
                            children: [
                              Icon(
                                Icons.multitrack_audio,
                                color:
                                    Get.theme.colorScheme.onTertiaryContainer,
                              ),
                              AudioDurationWidget(
                                link: mediaPath,
                                decoration: Get.theme.textTheme.labelLarge!
                                    .copyWith(
                                      overflow: TextOverflow.clip,
                                      color: Get
                                          .theme
                                          .colorScheme
                                          .onTertiaryContainer,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                } else {
                  return const Placeholder();
                }
              }).toList(),
            ),
          );
        },
      );
    });
  }
}
