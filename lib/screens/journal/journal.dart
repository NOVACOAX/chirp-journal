import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:get/get.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/quill_json.dart';
import 'package:chirp_journal/screens/journal/media_carousel.dart';
import 'package:chirp_journal/screens/journal/journal_floating_action_button.dart';
import 'package:chirp_journal/screens/journal/journal_text_edit_toolbar.dart';
import 'package:chirp_journal/screens/other/feedback.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/home_rows.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:path/path.dart' as path;
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/widgets/favorite_icon_button.dart';
import 'package:share_plus/share_plus.dart';

class Journal extends StatefulWidget {
  final String entryId;
  final bool isTwoPane;
  final SearchController searchController;

  const Journal({
    super.key,
    required this.entryId,
    required this.searchController,
    this.isTwoPane = false,
  });

  @override
  State<Journal> createState() => _JournalState();
}

class _JournalState extends State<Journal> {
  late QuillController _controller;
  final TextEditingController labelController = TextEditingController();
  final RxList<MapEntry<MediaType, String>> selectedMedia =
      <MapEntry<MediaType, String>>[].obs;
  // final String entryId = Get.arguments?['entryId'] ?? '';
  var entry = Rx<JournalModel?>(null);
  bool isEmpty = true;
  late RxInt mediaCount;
  final FocusNode _quillFocusNode = FocusNode();
  var keyboardVisibilityController = KeyboardVisibilityController();
  RxBool showTextFormat = false.obs;

  @override
  void dispose() {
    saveJournal();
    _controller.dispose();
    labelController.dispose();
    _quillFocusNode.dispose();
    super.dispose();
  }

  Future<String?> _handleImagePaste(Uint8List imageBytes) async {
    Analytics.logEvent(
      name: 'image_pasted',
      parameters: {
        'entry_id': entry.value?.id,
        'timestamp': DateTime.now().toIso8601String(),
      },
    );
    var media = XFile.fromData(imageBytes, mimeType: 'image/png');
    var imageList = [];
    if (AppFunctions().isImageFile(media.path)) {
      String name =
          'MA_IMG-${DateTime.now().microsecondsSinceEpoch.toString()}${path.extension(media.path)}';
      var results = await AppFunctions().saveFile(
        isOnline: false,
        file: File(media.path),
        name: name,
        type: Filetype.image,
      );
      if (results != null) {
        imageList.add(name);
      }
    }
    if (imageList.isNotEmpty) {
      entry.value!.images = [...(entry.value!.images ?? []), ...imageList];
      JournalEntriesController().saveEntriesToLocalStorage(entry.value);
      Analytics.logAddMedia(type: FileSelectType.image);
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _controller = QuillController.basic(
      config: QuillControllerConfig(
        // * Image paste is only available through Quill's experimental
        // * clipboard API. Recheck this when upgrading flutter_quill.
        // ignore: experimental_member_use
        clipboardConfig: QuillClipboardConfig(onImagePaste: _handleImagePaste),
      ),
    );
    if (widget.entryId.isNotEmpty) {
      entry.value = journalEntriesList.firstWhere(
        (element) => element.id == widget.entryId,
      );

      String jsonString = entry.value?.json ?? '';
      if (jsonString.isNotEmpty) {
        _controller.document = quillDocumentFromJsonString(jsonString);
        addListenerToController(_controller);
      }
    }
  }

  void addListenerToController(QuillController controller) {
    controller.addListener(() {
      final journalString = controller.document.toDelta().toString();
      if ((journalString.endsWith(' ⏎ ⟩') || journalString.endsWith('.⏎ ⟩')) &&
          !journalString.endsWith('insert⟨ ⏎ ⟩') &&
          !(entry.value?.isDeleted ?? true)) {
        final jsonString = jsonEncode(controller.document.toDelta().toJson());
        entry.value!.json = jsonString;
        JournalEntriesController.instance.saveEntriesToLocalStorage(
          entry.value,
        );
      }
    });
  }

  void saveJournal() {
    // * Save when Journal data when disposing.
    // * After a delete, the entry is a tombstone: writing the editor's text
    // * back into it would keep deleted content on disk and in backups.
    if (entry.value == null || entry.value!.isDeleted) return;
    final jsonString = jsonEncode(_controller.document.toDelta().toJson());
    entry.value!.json = jsonString;
    JournalEntriesController.instance.saveEntriesToLocalStorage(entry.value);
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.bottom, SystemUiOverlay.top],
    );

    return Obx(() {
      mediaCount = RxInt(
        (entry.value?.images?.length ?? 0) +
            (entry.value?.videos?.length ?? 0) +
            (entry.value?.audio?.length ?? 0),
      );
      String title = '';

      if (entry.value != null) {
        title =
            '${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.day)}, ${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.date)} ${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.month)} ${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.year)}';
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          Navigator.of(context).maybePop();
          DialogHelper.errorSnackBar(top: true, body: 'Entry not found');
        });
      }
      return KeyboardVisibilityBuilder(
        builder: (context, isKeyboardVisible) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            appBar: _journalTopAppBar(title),
            bottomNavigationBar: _journalBottomAppBar(),
            floatingActionButton: !showTextFormat.value
                ? JournalFAB(entry: entry.value!)
                : null,
            floatingActionButtonLocation:
                FloatingActionButtonLocation.endContained,
            body: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (mediaCount >= 1)
                        Padding(
                          padding: const EdgeInsets.only(top: 8.0),
                          child: JournalCarousel(
                            journalId: widget.entryId,
                            isTwoPane: widget.isTwoPane,
                            title: title,
                          ),
                        ),
                      if (mediaCount >= 1)
                        Padding(
                          padding: const EdgeInsets.only(right: 4.0),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton(
                                onPressed: () {
                                  Get.toNamed(
                                    RouteClass.journalGrid,
                                    arguments: {
                                      'entryId': widget.entryId,
                                      'title': title,
                                      'isTwoPane': widget.isTwoPane,
                                    },
                                  );
                                },
                                child: const Text('Show all'),
                              ),
                            ],
                          ),
                        ),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: mediaCount >= 1
                              ? constraints.maxHeight < 250
                                    ? 0
                                    : constraints.maxHeight - 256.0
                              : constraints.maxHeight,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            ConstrainedBox(
                              constraints: BoxConstraints(
                                minHeight: mediaCount >= 1 ? 200 : 400,
                                maxHeight: double.infinity,
                              ),
                              child: QuillEditor.basic(
                                controller: _controller,
                                focusNode: _quillFocusNode,
                                config: const QuillEditorConfig(
                                  scrollPhysics: NeverScrollableScrollPhysics(),
                                  scrollable: false,
                                  expands: false,
                                  placeholder: 'How was your day?',
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 12,
                                  ),
                                ),
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (!isKeyboardVisible)
                                  Padding(
                                    padding: const EdgeInsets.all(8.0),
                                    child: SizedBox(
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            AppFunctions()
                                                .formatFirebaseTimestamp(
                                                  Timestamp.fromDate(
                                                    entry.value!.timestamp!,
                                                  ),
                                                  TimeFormatType.time,
                                                ),
                                            style: Get
                                                .theme
                                                .textTheme
                                                .labelLarge!
                                                .copyWith(
                                                  color: Get
                                                      .theme
                                                      .colorScheme
                                                      .outline,
                                                ),
                                          ),
                                          if (entry
                                                  .value
                                                  ?.address
                                                  ?.isNotEmpty ??
                                              false)
                                            Text(
                                              '  .',
                                              style: Get
                                                  .theme
                                                  .textTheme
                                                  .labelLarge!
                                                  .copyWith(
                                                    color: Get
                                                        .theme
                                                        .colorScheme
                                                        .outline,
                                                  ),
                                            ),
                                          if (entry
                                                  .value
                                                  ?.address
                                                  ?.isNotEmpty ??
                                              false)
                                            Expanded(
                                              child: Padding(
                                                padding: const EdgeInsets.only(
                                                  left: 8.0,
                                                ),
                                                child: Text(
                                                  '${entry.value?.address}',
                                                  // overflow: TextOverflow.ellipsis,
                                                  style: Get
                                                      .theme
                                                      .textTheme
                                                      .labelLarge!
                                                      .copyWith(
                                                        color: Get
                                                            .theme
                                                            .colorScheme
                                                            .outline,
                                                      ),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                if ((entry.value?.labels?.isNotEmpty ??
                                        false) &&
                                    !isKeyboardVisible)
                                  Padding(
                                    padding: const EdgeInsets.all(8.0),
                                    child: Wrap(
                                      alignment: WrapAlignment.start,
                                      spacing: 4.0,
                                      runSpacing: 4.0,
                                      children: entry.value!.labels!.map((
                                        label,
                                      ) {
                                        return InkWell(
                                          onTap: () {
                                            if (!widget.isTwoPane) {
                                              Navigator.of(context).maybePop();
                                            }
                                            widget.searchController.text =
                                                'tags > $label';
                                            widget.searchController.openView();
                                          },
                                          child: Chip(
                                            label: Text(label),
                                            backgroundColor: Get
                                                .theme
                                                .colorScheme
                                                .secondaryContainer,
                                            labelStyle: Get
                                                .theme
                                                .textTheme
                                                .labelMedium
                                                ?.copyWith(
                                                  color: Get
                                                      .theme
                                                      .colorScheme
                                                      .onSecondaryContainer,
                                                ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      );
    });
  }

  AppBar _journalTopAppBar(String title) {
    return AppBar(
      leading: IconButton(
        onPressed: () {
          Navigator.of(context).maybePop();
        },
        icon: const Icon(Icons.arrow_back),
      ),
      title: InkWell(
        onTap: () async {
          bool results = await AppFunctions().changeDate(
            entryId: widget.entryId,
          );
          if (results) {
            setState(() {});
          }
        },
        child: Text(title),
      ),
      centerTitle: false,
      backgroundColor: widget.isTwoPane
          ? Color.lerp(
              Get.theme.colorScheme.surfaceContainerHighest,
              Get.theme.colorScheme.surface,
              0.5,
            )
          : Get.theme.colorScheme.surfaceContainerHighest,
      elevation: widget.isTwoPane ? 0 : 1,
      actions: [
        SizedBox(
          width: 41,
          child: PopupMenuButton(
            padding: const EdgeInsets.all(6),
            itemBuilder: (BuildContext context) {
              return [
                PopupMenuItem(
                  value: 'pin',
                  child: Text(
                    (entry.value?.pinned ?? false) ? 'Unpin' : 'Pin to top',
                  ),
                ),
                const PopupMenuItem(value: 'share', child: Text('Share')),
                const PopupMenuItem(value: 'date', child: Text('Change date')),
                const PopupMenuItem(
                  value: 'feedback',
                  child: Text('Give feedback'),
                ),
                PopupMenuItem(
                  value: 'Delete',
                  child: Text(
                    'Delete entry',
                    style: TextStyle(color: Get.theme.colorScheme.primary),
                  ),
                ),
              ];
            },
            onSelected: (value) async {
              if (value == 'pin') {
                final current = entry.value;
                if (current == null) return;
                if (!current.pinned && !canPinAnother(journalEntriesList)) {
                  DialogHelper.infoSnackBar(
                    body: 'You can pin up to $maxPinned entries. '
                        'Unpin one first.',
                  );
                  return;
                }
                current.pinned = !current.pinned;
                await JournalEntriesController.instance
                    .saveEntriesToLocalStorage(current);
                setState(() {});
                DialogHelper.successSnackBar(
                  body: current.pinned
                      ? 'Pinned to Home'
                      : 'Unpinned',
                );
              } else if (value == 'share') {
                saveJournal();
                String text = _controller.document.toPlainText();
                Get.dialog(
                  transitionDuration: const Duration(milliseconds: 100),
                  AlertDialog(
                    title: const Text('Share entry'),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          title: const Text('Share text'),
                          onTap: () async {
                            Navigator.of(Get.overlayContext!).pop();
                            final result = await Share.share(
                              text,
                              subject: 'Journal Entry: $title',
                            );
                            if (result.status != ShareResultStatus.dismissed) {
                              Analytics.logShare(
                                contentType: EntryShareContentType.text,
                                entryId: entry.value!.id!,
                                raw: result.raw,
                              );
                            }
                          },
                        ),
                        if (mediaCount.value != 0)
                          ListTile(
                            title: const Text('Share media'),
                            onTap: () async {
                              Navigator.of(Get.overlayContext!).pop();
                              List<XFile> mediaPaths = [];
                              for (var image in entry.value?.images ?? []) {
                                mediaPaths.add(
                                  XFile(
                                    AppFunctions().getFilePath(
                                          type: Filetype.image,
                                          name: image,
                                        ) ??
                                        '',
                                  ),
                                );
                              }
                              for (var video in entry.value?.videos ?? []) {
                                mediaPaths.add(
                                  XFile(
                                    AppFunctions().getFilePath(
                                          type: Filetype.video,
                                          name: video,
                                        ) ??
                                        '',
                                  ),
                                );
                              }
                              for (var audio in entry.value?.audio ?? []) {
                                mediaPaths.add(
                                  XFile(
                                    AppFunctions().getFilePath(
                                          type: Filetype.audio,
                                          name: audio,
                                        ) ??
                                        '',
                                  ),
                                );
                              }
                              final result = await Share.shareXFiles(
                                mediaPaths,
                                subject: 'Journal Entry: $title',
                              );
                              if (result.status !=
                                  ShareResultStatus.dismissed) {
                                Analytics.logShare(
                                  contentType: EntryShareContentType.media,
                                  entryId: entry.value!.id!,
                                  raw: result.raw,
                                );
                              }
                            },
                          ),
                        ListTile(
                          title: const Text('Customized image'),
                          onTap: () {
                            Get.offAndToNamed(
                              '/imageShareScreen',
                              arguments: {
                                'textController': _controller,
                                'entryId': entry.value!.id!,
                                'date':
                                    '${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.date)} ${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.month)} ${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.year)}',
                              },
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                );
              } else if (value == 'date') {
                bool results = await AppFunctions().changeDate(
                  entryId: widget.entryId,
                );
                if (results) {
                  setState(() {});
                }
              } else if (value == 'feedback') {
                saveJournal();
                showFeedbackOverlay();
              } else if (value == 'Delete') {
                bool prompted = false;
                await Get.dialog(
                  AlertDialog(
                    title: const Text('Confirm Deletion'),
                    content: const Text(
                      'Are you sure you want to delete this entry? This action cannot be undone.',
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
                  if (entry.value?.id?.isNotEmpty ?? false) {
                    await JournalEntriesController.instance.deleteEntry(
                      id: entry.value?.id ?? '',
                    );
                  }
                  // ignore: use_build_context_synchronously
                  Navigator.of(context).maybePop();
                  DialogHelper.successSnackBar(
                    top: true,
                    body: 'The entry has been deleted successfully',
                  );
                }
              }
            },
          ),
        ),
      ],
    );
  }

  BottomAppBar _journalBottomAppBar() => BottomAppBar(
    color: widget.isTwoPane
        ? Color.lerp(
            Get.theme.colorScheme.surfaceContainerHighest,
            Get.theme.colorScheme.surface,
            0.5,
          )
        : Get.theme.colorScheme.surface,
    elevation: widget.isTwoPane ? 0 : 1,
    child: Obx(() {
      return !showTextFormat.value
          ? Row(
              children: [
                FavoriteIconButton(entry: ValueNotifier(entry.value)),
                IconButton(
                  onPressed: () async {
                    bool results = await AppFunctions().updateLabels(
                      entryId: widget.entryId,
                      labelController: labelController,
                    );
                    if (results) {
                      setState(() {});
                    }
                  },
                  icon: const Icon(Icons.tag),
                ),
                IconButton(
                  onPressed: () {
                    showTextFormat.value = !showTextFormat.value;
                    setState(() {});
                  },
                  icon: const Icon(Icons.text_format),
                ),
              ],
            )
          : JournalPrimaryToolbar(
              controller: _controller,
              entryId: entry.value?.id ?? '',
              toolbarHeight: 50,
              toggleShowTextFormat: () {
                showTextFormat.value = !showTextFormat.value;
                setState(() {});
              },
            );
    }),
  );
}
