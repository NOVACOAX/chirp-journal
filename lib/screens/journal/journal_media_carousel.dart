import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/widgets/vault/vault_media_gate.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/services/vault/vault_entries.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/audio_player_widget.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/widgets/video_play_widget.dart';
import 'package:chirp_journal/widgets/zoomable_media.dart';
import 'package:share_plus/share_plus.dart';

class MediaCarousel extends StatefulWidget {
  final List<Map<String, dynamic>> mediaList;
  final String title;
  final int startAt;

  /// Shows a button in the top bar that closes the viewer and opens the
  /// entry the item on screen belongs to. Off when opened from inside
  /// that entry.
  final bool showEntryButton;

  const MediaCarousel({
    super.key,
    required this.mediaList,
    this.title = 'Media',
    this.startAt = 0,
    this.showEntryButton = false,
  });

  @override
  State<MediaCarousel> createState() => _MediaCarouselState();
}

class _MediaCarouselState extends State<MediaCarousel> {
  late final PageController _pages = PageController(initialPage: _startIndex);
  late final currentIndex = _startIndex.obs;

  /// While a photo or video is zoomed, a swipe pans it instead of moving to
  /// the next item or closing the viewer.
  bool _zoomed = false;

  int get _startIndex => widget.mediaList.isEmpty
      ? 0
      : widget.startAt.clamp(0, widget.mediaList.length - 1);

  /// Locking the vault closes the viewer when it shows vault media.
  VaultEditor? _vaultViewer;

  @override
  void initState() {
    super.initState();
    final vaultId = widget.mediaList
        .map((m) => m['entryId'])
        .whereType<String>()
        .where(VaultEntries.contains)
        .firstOrNull;
    if (vaultId != null) {
      _vaultViewer = VaultEditor(vaultId, flush: () {}, close: _closeViewer);
      VaultService.instance.addEditor(_vaultViewer!);
    }
  }

  void _closeViewer() {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    if (route == null) return;
    if (!route.isCurrent) navigator.popUntil((r) => r == route);
    navigator.pop();
  }

  @override
  void dispose() {
    final viewer = _vaultViewer;
    if (viewer != null) VaultService.instance.removeEditor(viewer);
    _pages.dispose();
    super.dispose();
  }

  void _onZoomChanged(bool zoomed) {
    if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
  }

  /// The entry the item on screen belongs to, if it is still there.
  String? get _currentEntryId {
    if (widget.mediaList.isEmpty) return null;
    final id = widget.mediaList[currentIndex.value]['entryId'];
    if (id is! String || id.isEmpty) return null;
    final entry = findEntry(id);
    return entry == null || entry.isDeleted ? null : id;
  }

  void _goToEntry() {
    final id = _currentEntryId;
    if (id == null) return;
    Navigator.of(context).pop();
    selectedEntryId.value = id;
  }

  Widget _page(Map<String, dynamic> media) {
    final type = media['type'];
    if (type == MediaType.image) {
      final uri = Uri.tryParse(media['path']);
      final isUrl = uri != null && uri.hasScheme && uri.host.isNotEmpty;
      return ZoomableMedia(
        onZoomChanged: _onZoomChanged,
        child: Center(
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
                  fit: BoxFit.contain,
                )
              : VaultMediaGate(
                  path: media['path'],
                  builder: (_) =>
                      Image.file(File(media['path']), fit: BoxFit.contain),
                ),
        ),
      );
    }
    if (type == MediaType.video) {
      // * Pinch only: a double-tap would hold back the tap that plays it.
      return ZoomableMedia(
        doubleTapZoom: false,
        onZoomChanged: _onZoomChanged,
        child: Center(
          child: VaultMediaGate(
            path: media['path'],
            builder: (_) => VideoPlayerWidget(link: media['path']),
          ),
        ),
      );
    }
    if (type == MediaType.audio) {
      return VaultMediaGate(
        path: media['path'],
        builder: (_) => AudioPlayerWidget(link: media['path']),
      );
    }
    return const SizedBox();
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.bottom, SystemUiOverlay.top],
    );
    if (widget.mediaList.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Navigator.of(context).maybePop();
        DialogHelper.errorSnackBar(top: true, body: 'No media to show');
      });
      return const Scaffold();
    }
    return Scaffold(
      appBar: AppBar(
        scrolledUnderElevation: 0,
        elevation: 2,
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (widget.showEntryButton)
            Obx(
              () => currentIndex.value >= 0 && _currentEntryId != null
                  ? IconButton(
                      tooltip: 'Go to entry',
                      onPressed: _goToEntry,
                      icon: const Icon(Icons.article_outlined),
                    )
                  : const SizedBox.shrink(),
            ),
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
                  ExternalActivity.run(
                    () => Share.shareXFiles([
                      XFile(widget.mediaList[currentIndex.value]['path']),
                    ], subject: 'Journal Entry: ${widget.title}'),
                  );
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
          direction: _zoomed
              ? DismissDirection.none
              : DismissDirection.vertical,
          background: Container(color: Get.theme.colorScheme.surface),
          onDismissed: (_) => Navigator.of(context).pop(),
          resizeDuration: const Duration(milliseconds: 5),
          child: PageView.builder(
            controller: _pages,
            physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
            itemCount: widget.mediaList.length,
            onPageChanged: (index) {
              currentIndex.value = index;
            },
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: _page(widget.mediaList[index]),
            ),
          ),
        ),
      ),
    );
  }
}
