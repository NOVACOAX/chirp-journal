import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:flutter_staggered_grid_view/flutter_staggered_grid_view.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/audio_duration_widget.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/widgets/video_thumbnail_widget.dart';

class JournalGrid extends StatefulWidget {
  final String entryId;
  final String title;
  final bool isTwoPane;

  const JournalGrid({
    super.key,
    required this.entryId,
    this.isTwoPane = false,
    this.title = 'Media',
  });

  @override
  State<JournalGrid> createState() => _JournalGridState();
}

class _JournalGridState extends State<JournalGrid> {
  final RxList<Map<String, dynamic>> mediaItems = RxList<Map<String, dynamic>>(
    [],
  );
  final RxList<Map<String, dynamic>> selectedMedia =
      RxList<Map<String, dynamic>>([]);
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
      (e) => e.id == widget.entryId,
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
          'entryId': widget.entryId,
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
          'entryId': widget.entryId,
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
          'entryId': widget.entryId,
        });
      }
    }
    mediaItems.value = items;
  }

  bool _hasMediaListChanged({int? oldMediaLength}) {
    final entry = journalEntriesList.firstWhereOrNull(
      (element) => element.id == widget.entryId,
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
      return Scaffold(
        appBar: selectedMedia.isEmpty
            ? AppBar(
                elevation: 1,
                leading: IconButton(
                  onPressed: () {
                    Navigator.of(context).maybePop();
                  },
                  icon: const Icon(Icons.arrow_back),
                ),
                title: Text(widget.title),
              )
            : _journalSelectedAppBar(),
        body: LayoutBuilder(
          builder: (context, constraints) {
            int gridColumns;
            if (constraints.maxWidth <= 600) {
              gridColumns = 3;
            } else if (constraints.maxWidth > 600 && widget.isTwoPane) {
              // * Calculate additional columns based on the width
              int additionalColumns = ((constraints.maxWidth - 600) / 200)
                  .floor();
              gridColumns = 3 + additionalColumns;
            } else {
              gridColumns = 3;
            }
            return Padding(
              padding: const EdgeInsets.all(8.0),
              child: MasonryGridView.count(
                crossAxisCount: gridColumns,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                shrinkWrap: true,
                physics: const BouncingScrollPhysics(),
                itemCount: mediaItems.length,
                itemBuilder: (context, index) {
                  final mediaEntry = mediaItems[index];
                  final MediaType mediaType = mediaEntry['type'];
                  final String mediaPath = mediaEntry['path'];
                  final uri = Uri.tryParse(mediaPath);
                  final isUrl =
                      uri != null && uri.hasScheme && uri.host.isNotEmpty;
                  // String fileName = p.basename(mediaPath);

                  bool isSelected = false;
                  if (selectedMedia.contains(mediaEntry)) {
                    isSelected = true;
                  }

                  ThumbnailWidget? videoThumb;
                  if (mediaType == MediaType.video) {
                    videoThumb = ThumbnailWidget(
                      videoPath: mediaPath,
                      height: constraints.maxHeight / 2,
                      aspectRatio: 1 / 1,
                    );
                  }

                  return GestureDetector(
                    onLongPress: () {
                      if (selectedMedia.isNotEmpty) {
                        return;
                      } else {
                        selectedMedia.add(mediaEntry);
                      }
                    },
                    child: InkWell(
                      onTap: () {
                        if (selectedMedia.isEmpty) {
                          Get.toNamed(
                            RouteClass.mediaCarousel,
                            arguments: {
                              'mediaList': mediaItems,
                              'title': widget.title,
                              'startAt': index,
                            },
                          );
                        } else if (selectedMedia.contains(mediaEntry)) {
                          selectedMedia.remove(mediaEntry);
                        } else {
                          selectedMedia.add(mediaEntry);
                        }
                      },
                      child: Padding(
                        padding: isSelected
                            ? const EdgeInsets.all(4)
                            : EdgeInsets.zero,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Container(
                            constraints: const BoxConstraints(),
                            color: Get.theme.colorScheme.tertiaryContainer,
                            child: Stack(
                              children: [
                                if (mediaType == MediaType.image)
                                  Center(
                                    child: isUrl
                                        ? CachedNetworkImage(
                                            imageUrl: mediaPath,
                                            placeholder: (context, url) =>
                                                const CircularProgressIndicator(),
                                            errorWidget:
                                                (context, url, error) => Center(
                                                  child: Icon(
                                                    Icons.error,
                                                    color: Get
                                                        .theme
                                                        .colorScheme
                                                        .onTertiaryContainer,
                                                  ),
                                                ),
                                            fit: BoxFit.cover,
                                            width: double.infinity,
                                          )
                                        : Image.file(
                                            File(mediaPath),
                                            fit: BoxFit.cover,
                                            width: double.infinity,
                                          ),
                                  )
                                else if (mediaType == MediaType.video)
                                  Stack(
                                    alignment: AlignmentDirectional.center,
                                    children: [
                                      ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          minWidth: double.infinity,
                                          maxWidth: double.infinity,
                                          minHeight: 100,
                                        ),
                                        child: videoThumb,
                                      ),
                                      const Positioned(
                                        top: 4,
                                        right: 4,
                                        child: Icon(
                                          Icons.movie,
                                          color: Colors.white,
                                        ),
                                      ),
                                      const Align(
                                        child: Center(
                                          child: Icon(
                                            Icons.play_arrow,
                                            color: Colors.white,
                                            size: 36,
                                          ),
                                        ),
                                      ),
                                    ],
                                  )
                                else if (mediaType == MediaType.audio)
                                  LayoutBuilder(
                                    builder: (context, constraints) {
                                      double size = constraints.maxWidth;
                                      return Container(
                                        height: size,
                                        width: size,
                                        color: Get
                                            .theme
                                            .colorScheme
                                            .tertiaryContainer,
                                        child: Center(
                                          child: Column(
                                            mainAxisAlignment:
                                                MainAxisAlignment.center,
                                            spacing: 4.0,
                                            children: [
                                              Icon(
                                                Icons.multitrack_audio,
                                                size: 36,
                                                color: Get
                                                    .theme
                                                    .colorScheme
                                                    .onTertiaryContainer,
                                              ),
                                              AudioDurationWidget(
                                                link: mediaPath,
                                                decoration: Get
                                                    .theme
                                                    .textTheme
                                                    .labelLarge!
                                                    .copyWith(
                                                      color: Get
                                                          .theme
                                                          .colorScheme
                                                          .onTertiaryContainer,
                                                    ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                if (isSelected)
                                  Positioned(
                                    top: 0,
                                    right: 0,
                                    bottom: 0,
                                    left: 0,
                                    child: Container(
                                      color: Get.theme.colorScheme.primary
                                          .withValues(alpha: 0.2),
                                      child: const Center(
                                        child: Icon(
                                          Icons.check,
                                          size: 50,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            );
          },
        ),
      );
    });
  }

  AppBar _journalSelectedAppBar() {
    return AppBar(
      title: Text('${selectedMedia.length} selected'),
      elevation: 3,
      leading: IconButton(
        onPressed: () {
          selectedMedia.clear();
          setState(() {});
        },
        icon: const Icon(Icons.close),
      ),
      actions: [
        IconButton(
          icon: const Icon(Icons.delete),
          onPressed: () async {
            bool prompted = false;
            await Get.dialog(
              AlertDialog(
                title: const Text('Confirm Deletion'),
                content: const Text(
                  'Are you sure you want to delete these media entries? This action cannot be undone.',
                ),
                actions: [
                  TextButton(
                    onPressed: () {
                      Navigator.of(Get.overlayContext!).pop();
                    },
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: () {
                      prompted = true;
                      Navigator.of(Get.overlayContext!).pop();
                    },
                    child: const Text('Delete'),
                  ),
                ],
              ),
            );
            if (prompted) {
              DialogHelper.showLoading();
              List<Map<MediaType, String>> mediaList = selectedMedia.map((
                entry,
              ) {
                return <MediaType, String>{
                  entry['type'] as MediaType: entry['path'] as String,
                };
              }).toList();
              await JournalEntriesController.instance.removeMediaFromEntry(
                entryId: widget.entryId,
                mediaList: mediaList,
              );
              DialogHelper.hideLoading();
            }
            selectedMedia.clear();
            setState(() {});
          },
        ),
      ],
    );
  }
}
