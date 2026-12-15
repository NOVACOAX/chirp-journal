import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:chirp_journal/widgets/nib/nib_empty_state.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/media/media_media_indicator.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/shared/variables.dart';

class Media extends StatefulWidget {
  final List<JournalModel>? selectedEntries;
  final void Function(List<JournalModel>)? updatedSelectedEntries;
  final BoxConstraints constraints;
  const Media({
    super.key,
    this.selectedEntries = const [],
    this.updatedSelectedEntries,
    required this.constraints,
  });

  @override
  State<Media> createState() => _MediaState();
}

class _MediaState extends State<Media> {
  @override
  void dispose() {
    super.dispose();
  }

  Filetype _convertMediaTypeToFiletype(MediaType mediaType) {
    switch (mediaType) {
      case MediaType.image:
        return Filetype.image;
      case MediaType.video:
        return Filetype.video;
      case MediaType.audio:
        return Filetype.audio;
    }
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.bottom, SystemUiOverlay.top],
    );

    return Obx(() {
      // * Build a list of media items from each journal entry.
      // * Each item in the list is a map containing the JournalModel, the media type, and the file path.
      List<Map<String, dynamic>> mediaItems = [];
      for (var entry in journalEntriesList) {
        if (entry.images?.isNotEmpty ?? false) {
          for (var image in entry.images!) {
            mediaItems.add({
              'entry': entry,
              'media': image,
              'type': 'image',
              'mediaType': MediaType.image,
            });
          }
        }
        if (entry.videos?.isNotEmpty ?? false) {
          for (var video in entry.videos!) {
            mediaItems.add({
              'entry': entry,
              'media': video,
              'type': 'video',
              'mediaType': MediaType.video,
            });
          }
        }
        if (entry.audio?.isNotEmpty ?? false) {
          for (var audio in entry.audio!) {
            mediaItems.add({
              'entry': entry,
              'media': audio,
              'type': 'audio',
              'mediaType': MediaType.audio,
            });
          }
        }
      }

      if (mediaItems.isEmpty) {
        return const NibEmptyState(
          motion: NibAnimation.peek,
          title: 'No photos or videos yet',
          body:
              'Photos, videos and voice notes you add to entries show up '
              'here.',
        );
      }

      return Scaffold(
        backgroundColor: Colors.transparent,
        body: Builder(
          builder: (context) {
            return CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(5),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: widget.constraints.maxWidth <= 600
                          ? 2
                          : widget.constraints.maxWidth <= 800
                          ? 3
                          : 5,
                      crossAxisSpacing: 6.0,
                      mainAxisSpacing: 6.0,
                      childAspectRatio: 1.3,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      childCount: mediaItems.length,
                      (BuildContext context, int index) {
                        final mediaItem = mediaItems[index];
                        final JournalModel entry = mediaItem['entry'];
                        final String mediaPathValue = mediaItem['media'];
                        final String type = mediaItem['type'];

                        bool isSelected = false;
                        if (widget.selectedEntries != null &&
                            widget.selectedEntries!.contains(entry)) {
                          isSelected = true;
                        } else {
                          isSelected = false;
                        }
                        return InkWell(
                          key: ValueKey('${entry.id}_$index'),
                          onLongPress: () {
                            if (widget.selectedEntries == null) return;
                            if (widget.selectedEntries?.isNotEmpty ?? false) {
                              return;
                            }
                            if (widget.selectedEntries != null &&
                                widget.selectedEntries!.contains(entry)) {
                              List<JournalModel> updatedEntries = [
                                ...(widget.selectedEntries ?? [])
                                    .cast<JournalModel>(),
                              ];
                              updatedEntries.remove(entry);
                              if (widget.updatedSelectedEntries == null) return;
                              widget.updatedSelectedEntries!(updatedEntries);
                            } else {
                              List<JournalModel> updatedEntries = [
                                ...(widget.selectedEntries ?? [])
                                    .cast<JournalModel>(),
                                entry,
                              ];
                              if (widget.updatedSelectedEntries == null) return;
                              widget.updatedSelectedEntries!(updatedEntries);
                            }
                          },
                          onDoubleTap: () {
                            if (widget.selectedEntries?.isEmpty ?? true) {
                              selectedEntryId.value = entry.id!;
                            }
                          },
                          onTap: () {
                            if (widget.selectedEntries?.isEmpty ?? true) {
                              // selectedEntryId.value = entry.id!;
                              // * Every item, so a swipe moves to the next.
                              Get.toNamed(
                                RouteClass.mediaCarousel,
                                arguments: {
                                  'mediaList': [
                                    for (final item in mediaItems)
                                      {
                                        'type': item['mediaType'],
                                        'path':
                                            AppFunctions().getFilePath(
                                              type: _convertMediaTypeToFiletype(
                                                item['mediaType'],
                                              ),
                                              name: item['media'],
                                            ) ??
                                            item['media'],
                                        'entryId':
                                            (item['entry'] as JournalModel).id,
                                      },
                                  ],
                                  'title': 'Media',
                                  'startAt': index,
                                  'showEntryButton': true,
                                },
                              );
                            } else {
                              if (widget.selectedEntries != null &&
                                  widget.selectedEntries!.contains(entry)) {
                                List<JournalModel> updatedEntries = [
                                  ...(widget.selectedEntries ?? [])
                                      .cast<JournalModel>(),
                                ];
                                updatedEntries.remove(entry);
                                if (widget.updatedSelectedEntries == null) {
                                  return;
                                }
                                widget.updatedSelectedEntries!(updatedEntries);
                              } else {
                                List<JournalModel> updatedEntries = [
                                  ...(widget.selectedEntries ?? [])
                                      .cast<JournalModel>(),
                                  entry,
                                ];
                                if (widget.updatedSelectedEntries == null) {
                                  return;
                                }
                                widget.updatedSelectedEntries!(updatedEntries);
                              }
                            }
                          },
                          child: Padding(
                            padding: isSelected
                                ? const EdgeInsets.all(4)
                                : EdgeInsets.zero,
                            child: MediaIndicator(
                              entry: entry,
                              isSelected: isSelected,
                              media: mediaPathValue,
                              mediaType: type,
                              constraints: widget.constraints,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      );
    });
  }
}
