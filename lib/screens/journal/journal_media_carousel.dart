import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:carousel_slider_plus/carousel_slider_plus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/audio_player_widget.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/widgets/video_play_widget.dart';
import 'package:share_plus/share_plus.dart';

class MediaCarousel extends StatefulWidget {
  final List<Map<String, dynamic>> mediaList;
  final String title;
  final int startAt;

  const MediaCarousel({
    super.key,
    required this.mediaList,
    this.title = 'Media',
    this.startAt = 0,
  });

  @override
  State<MediaCarousel> createState() => _MediaCarouselState();
}

class _MediaCarouselState extends State<MediaCarousel> {
  final CarouselControllerPlus carouselControllerPlus =
      CarouselControllerPlus();
  var currentIndex = 0.obs;

  // @override
  // void dispose() {
  //   carouselController.dispose();
  //   super.dispose();
  // }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.bottom, SystemUiOverlay.top],
    );
    List<Widget> widgetList = [];
    currentIndex.value = widget.startAt;
    if (widget.mediaList.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Navigator.of(context).maybePop();
        DialogHelper.errorSnackBar(top: true, body: 'No media to show');
      });
    } else {
      for (var media in widget.mediaList) {
        if (media['type'] == MediaType.image) {
          final uri = Uri.tryParse(media['path']);
          final isUrl = uri != null && uri.hasScheme && uri.host.isNotEmpty;
          Widget imageWidget = Center(
            child: InteractiveViewer(
              // boundaryMargin: const EdgeInsets.all(
              //     20), // * Allows panning beyond boundaries
              clipBehavior: Clip.none,
              minScale: 1.0,
              maxScale: 5.0,
              child: isUrl
                  ? CachedNetworkImage(
                      imageUrl: media['path'],
                      placeholder: (context, url) =>
                          const CircularProgressIndicator(),
                      errorWidget: (context, url, error) => Center(
                        child: Icon(
                          Icons.error,
                          color: Get.theme.colorScheme.onTertiaryContainer,
                        ),
                      ),
                      fit: BoxFit.fill,
                    )
                  : Image.file(File(media['path']), fit: BoxFit.cover),
            ),
          );
          widgetList.add(imageWidget);
        } else if (media['type'] == MediaType.video) {
          Widget videoWidget = VideoPlayerWidget(link: media['path']);
          widgetList.add(videoWidget);
        } else if (media['type'] == MediaType.audio) {
          Widget audioWidget = AudioPlayerWidget(link: media['path']);
          widgetList.add(audioWidget);
        }
      }
    }
    return Scaffold(
      appBar: AppBar(
        scrolledUnderElevation: 0,
        elevation: 2,
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          SizedBox(
            width: 41,
            child: PopupMenuButton(
              padding: const EdgeInsets.all(6),
              itemBuilder: (BuildContext context) {
                return [
                  if (widget.mediaList[currentIndex.value]['type'] ==
                          MediaType.image ||
                      widget.mediaList[currentIndex.value]['type'] ==
                          MediaType.video)
                    const PopupMenuItem(
                      value: 'save',
                      child: Text('Save To Gallery'),
                    ),
                  const PopupMenuItem(
                    value: 'share',
                    child: Text('Share Media'),
                  ),
                  if (widget.mediaList[currentIndex.value]['entryId'] != null &&
                      widget.mediaList[currentIndex.value]['entryId'] != '')
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(
                        'Delete Media',
                        style: TextStyle(color: Get.theme.colorScheme.primary),
                      ),
                    ),
                ];
              },
              onSelected: (value) async {
                if (value == 'save') {
                  DialogHelper.infoSnackBar(body: 'Saving');
                  AppFunctions().saveMediaToGallery(
                    widget.mediaList[currentIndex.value]['path'],
                  );
                } else if (value == 'share') {
                  Share.shareXFiles([
                    XFile(widget.mediaList[currentIndex.value]['path']),
                  ], subject: 'Journal Entry: ${widget.title}');
                } else if (value == 'delete') {
                  bool prompted = false;
                  await Get.dialog(
                    AlertDialog(
                      title: const Text('Confirm Deletion'),
                      content: const Text(
                        'Are you sure you want to delete this media entry? This action cannot be undone.',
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
                    var result = await AppFunctions().deleteFile(
                      filePath: widget.mediaList[currentIndex.value]['path'],
                    );
                    Navigator.of(Get.overlayContext!).pop();
                    if (result) {
                      await JournalEntriesController.instance
                          .removeMediaFromEntry(
                            entryId:
                                widget.mediaList[currentIndex.value]['entryId'],
                            mediaList: [
                              {
                                widget.mediaList[currentIndex
                                    .value]['type']: p.basename(
                                  widget.mediaList[currentIndex.value]['path'],
                                ),
                              },
                            ],
                          );
                      DialogHelper.successSnackBar(
                        top: true,
                        body: 'The Media has been deleted successfully',
                      );
                    } else {
                      DialogHelper.errorSnackBar(
                        top: true,
                        body: 'Something went wrong',
                      );
                    }
                  }
                }
              },
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Dismissible(
          key: const Key('key'),
          direction: DismissDirection.vertical,
          background: Container(color: Get.theme.colorScheme.surface),
          onDismissed: (_) => Navigator.of(context).pop(),
          resizeDuration: const Duration(milliseconds: 5),
          child: Center(
            child: RepaintBoundary(
              child: CarouselSlider(
                controller: carouselControllerPlus,
                options: CarouselOptions(
                  height: double.infinity,
                  enableInfiniteScroll: true,
                  onPageChanged: (index, reason) {
                    currentIndex.value = index;
                  },
                  reverse: false,
                  viewportFraction: 0.97,
                  enlargeCenterPage: true,
                  initialPage: widget.startAt,
                ),
                items: widgetList,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
