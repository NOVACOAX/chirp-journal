import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/screens/other/feedback.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

class ImageShareScreen extends StatefulWidget {
  final QuillController textController;
  final String date;
  final String entryId;
  const ImageShareScreen({
    super.key,
    required this.textController,
    required this.date,
    required this.entryId,
  });

  @override
  ImageShareScreenState createState() => ImageShareScreenState();
}

class ImageShareScreenState extends State<ImageShareScreen> {
  GlobalKey globalKey = GlobalKey();
  Rx<Color> selectedColor = const Color(0xFF434B00).obs;
  Rxn<String> selectedBg = Rxn<String>();
  RxDouble opacity = 1.0.obs;
  Rx<File?> imageFile = Rx<File?>(null);

  List<Color> colors = [
    const Color(0xFF434B00),
    const Color(0xFF46492F),
    const Color(0xFF224E44),
    Colors.red[700]!,
    Colors.blueGrey,
    Colors.blueAccent,
    Colors.yellow[900]!,
    Colors.deepOrange,
    Colors.deepPurple,
    Colors.grey[900]!,
  ];

  List<String> images = [
    '.assets/images/backgrounds/augustine-wong-li0iC0rjvvg-unsplash.webp',
    '.assets/images/backgrounds/praveen-kumar-mathivanan-j7qJLn4Chzs-unsplash.webp',
    '.assets/images/backgrounds/rodolfo-puchulu-jGfIzudYK_Q-unsplash.webp',
    '.assets/images/backgrounds/marjan-blan-qqz06qPB_F0-unsplash.webp',
    '.assets/images/backgrounds/augustine-wong-zB1JO_sWlOE-unsplash.webp',
    '.assets/images/backgrounds/luisa-denu-tq_dttGMPx0-unsplash.webp',
    '.assets/images/backgrounds/eberhard-grossgasteiger-J9NDmBVhN04-unsplash.webp',
    '.assets/images/backgrounds/glitch-lab-app-2d0Mk82TGI8-unsplash.webp',
    '.assets/images/backgrounds/bernard-hermant-OjwQ9WywGsw-unsplash.webp',
    '.assets/images/backgrounds/jake-nackos-C2PCa6DhlYE-unsplash.webp',
    '.assets/images/backgrounds/nahil-naseer-xljtGZ2-P3Y-unsplash.webp',
    '.assets/images/backgrounds/rikonavt-oEWdQsbRVZk-unsplash.webp',
  ];

  Future<void> _capturePng() async {
    RenderRepaintBoundary boundary =
        globalKey.currentContext!.findRenderObject() as RenderRepaintBoundary;
    ui.Image image = await boundary.toImage(pixelRatio: 4.0);
    ByteData? byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    Uint8List pngBytes = byteData!.buffer.asUint8List();

    final tempDir = await getTemporaryDirectory();
    final file = await File('${tempDir.path}/screenshot.png').create();
    await file.writeAsBytes(pngBytes);

    final result = await Share.shareXFiles([XFile(file.path)]);
    if (result.status != ShareResultStatus.dismissed) {
      Analytics.logShare(
        contentType: EntryShareContentType.customImage,
        entryId: widget.entryId,
        raw: result.raw,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Share Entry '),
        elevation: 2,
        actions: [
          PopupMenuButton(
            itemBuilder: (BuildContext context) {
              return [
                const PopupMenuItem(value: 'feedback', child: Text('Feedback')),
              ];
            },
            onSelected: (value) async {
              if (value == 'feedback') {
                showFeedbackOverlay();
              }
            },
          ),
        ],
      ),
      bottomNavigationBar: _bottomAppBar(),
      floatingActionButton: FloatingActionButton(
        onPressed: _capturePng,
        tooltip: 'Share Image',
        backgroundColor: Get.theme.colorScheme.tertiaryContainer,
        child: Icon(
          Icons.share,
          color: Get.theme.colorScheme.onTertiaryContainer,
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endContained,
      body: LayoutBuilder(
        builder: (context, constraints) {
          return Obx(() {
            return Container(
              color: Color.lerp(
                Get.theme.colorScheme.surface,
                selectedColor.value,
                0.4,
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Center(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: constraints.maxHeight - 32,
                    ),
                    child: Container(
                      width: constraints.maxWidth < 600 ? double.infinity : 600,
                      clipBehavior: Clip.hardEdge,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.25),
                            spreadRadius: 1,
                            blurRadius: 5,
                            offset: const Offset(2, 2),
                          ),
                        ],
                      ),
                      child: RepaintBoundary(
                        key: globalKey,
                        child: Stack(
                          children: [
                            if (selectedBg.value != null ||
                                imageFile.value != null)
                              Positioned(
                                top: 0,
                                bottom: 0,
                                right: 0,
                                left: 0,
                                child: imageFile.value != null
                                    ? Image.file(
                                        imageFile.value!,
                                        fit: BoxFit.cover,
                                        width: double.infinity,
                                        height: double.infinity,
                                      )
                                    : Image.asset(
                                        selectedBg.value ??
                                            '.assets/images/BG1.webp',
                                        fit: BoxFit.cover,
                                      ),
                              ),
                            Positioned(
                              top: 0,
                              bottom: 0,
                              right: 0,
                              left: 0,
                              child: Container(
                                color: selectedColor.value.withValues(
                                  alpha: opacity.value,
                                ),
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ListTile(
                                  horizontalTitleGap: 11,
                                  leading: Container(
                                    width: 48,
                                    height: 48,
                                    clipBehavior: Clip.hardEdge,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: userData.value.displayPicture != null
                                        ? CachedNetworkImage(
                                            imageUrl:
                                                userData.value.displayPicture ??
                                                'https://images.unsplash.com/photo-1591382386627-349b692688ff?q=80&w=1974&auto=format&fit=crop&ixlib=rb-4.0.3&ixid=M3wxMjA3fDB8MHxwaG90by1wYWdlfHx8fGVufDB8fHx8fA%3D%3D',
                                          )
                                        : Image.asset(
                                            '.assets/images/erik-jan-leusink---SDX4KWIbA-unsplash.webp',
                                          ),
                                  ),
                                  title: Text(
                                    userData.value.userName ?? 'Journal User',
                                    style: Get.theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: const Color(0xFFE5E2DA),
                                        ),
                                  ),
                                  subtitle: Text(
                                    widget.date,
                                    style: Get.theme.textTheme.labelLarge
                                        ?.copyWith(
                                          color: const Color(0xFFC8C7B7),
                                        ),
                                  ),
                                ),
                                ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxHeight:
                                        constraints.maxHeight - 64 - 64 - 32,
                                  ),
                                  child: ListTile(
                                    visualDensity: const VisualDensity(
                                      horizontal: 0,
                                      vertical: -4,
                                    ),
                                    title: Text(
                                      widget.textController.document
                                          .toPlainText(),
                                      overflow: TextOverflow.fade,
                                      style: Get.theme.textTheme.bodyLarge
                                          ?.copyWith(
                                            color: const Color(0xFFE5E2DA),
                                          ),
                                    ),
                                    // QuillEditor.basic(
                                    //   configurations: QuillEditorConfigurations(
                                    //     controller: widget.textController,
                                    //     checkBoxReadOnly: true,
                                    //     enableInteractiveSelection: false,
                                    //     scrollPhysics:
                                    //         const NeverScrollableScrollPhysics(),
                                    //     scrollable: true,
                                    //     maxHeight: constraints.maxHeight - 24,
                                    //     expands: false,
                                    //     // padding: const EdgeInsets.symmetric(
                                    //     //     horizontal: 16, vertical: 4),
                                    //   ),
                                    // ),
                                  ),
                                ),
                                const SizedBox(height: 4.0),
                                ListTile(
                                  horizontalTitleGap: 12,
                                  minVerticalPadding: 8,
                                  leading: Image.asset(
                                    Get.isDarkMode
                                        ? '.assets/images/chirp_journal_logo_dark.png'
                                        : '.assets/images/chirp_journal_logo.png',
                                    width: 32,
                                    fit: BoxFit.scaleDown,
                                  ),
                                  title: Text(
                                    'Chirp Journal',
                                    style: Get.theme.textTheme.labelSmall
                                        ?.copyWith(
                                          color: const Color(0xFFE5E2DA),
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          });
        },
      ),
    );
  }

  BottomAppBar _bottomAppBar() {
    return BottomAppBar(
      child: Row(
        children: [
          IconButton(
            onPressed: () {
              showModalBottomSheet(
                context: Get.context!,
                isScrollControlled: true,
                useSafeArea: true,
                barrierColor: Colors.transparent,
                builder: (context) {
                  return Obx(() {
                    return SingleChildScrollView(
                      physics: const BouncingScrollPhysics(),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16.0,
                          vertical: 12.0,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 8.0,
                              ),
                              child: Text(
                                'Background style',
                                style: Get.theme.textTheme.titleLarge,
                              ),
                            ),
                            Text(
                              'Color',
                              style: Get.theme.textTheme.titleMedium,
                            ),
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.all(8.0),
                                child: Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 10.0,
                                  runSpacing: 5.0,
                                  children: colors.map((color) {
                                    return GestureDetector(
                                      onTap: () {
                                        if (selectedBg.value == null) {
                                          opacity.value = 1;
                                        }
                                        selectedColor.value = color;
                                      },
                                      child: CircleAvatar(
                                        backgroundColor: color,
                                        radius: 15.0,
                                        child: selectedColor.value == color
                                            ? const Icon(
                                                Icons.check,
                                                color: Colors.white,
                                              )
                                            : null,
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                            Text(
                              'Images',
                              style: Get.theme.textTheme.titleMedium,
                            ),
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.all(8.0),
                                child: Wrap(
                                  alignment: WrapAlignment.center,
                                  spacing: 10.0,
                                  runSpacing: 10.0,
                                  children: images.map((image) {
                                    return GestureDetector(
                                      onTap: () {
                                        if (imageFile.value != null) {
                                          imageFile.value = null;
                                        }
                                        if (selectedBg.value == image) {
                                          selectedBg.value = null;
                                          opacity.value = 1;
                                        } else {
                                          if (selectedBg.value == null) {
                                            opacity.value = 0.6;
                                          }
                                          selectedColor.value =
                                              Colors.grey[900]!;
                                          selectedBg.value = image;
                                        }
                                      },
                                      child: Stack(
                                        children: [
                                          Container(
                                            clipBehavior: Clip.hardEdge,
                                            height: 50,
                                            width: 40,
                                            decoration: BoxDecoration(
                                              borderRadius:
                                                  BorderRadius.circular(4),
                                            ),
                                            child: Image.asset(
                                              image,
                                              fit: BoxFit.cover,
                                            ),
                                          ),
                                          if (selectedBg.value == image)
                                            const Positioned(
                                              top: 0,
                                              bottom: 0,
                                              right: 0,
                                              left: 0,
                                              child: Center(
                                                child: Icon(
                                                  Icons.check,
                                                  color: Colors.white,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                            if (selectedBg.value != null)
                              Slider(
                                value: opacity.value,
                                min: 0.0,
                                max: 1.0,
                                onChanged: (value) {
                                  opacity.value = value;
                                },
                              ),
                          ],
                        ),
                      ),
                    );
                  });
                },
              );
            },
            icon: const Icon(Icons.palette_outlined),
          ),
          Obx(() {
            return IconButton(
              onPressed: () async {
                if (imageFile.value != null) {
                  imageFile.value = null;
                } else {
                  // * Select image from gallery
                  var imageFiles = Rx<List<File?>>([]);
                  imageFiles.value = await AppFunctions().selectFiles(
                    type: FileSelectType.image,
                    allowMultiple: false,
                  );
                  if (imageFiles.value.isNotEmpty &&
                      AppFunctions().isImageFile(
                        imageFiles.value.first?.path ?? '',
                      )) {
                    selectedColor.value = Colors.grey[900]!;
                    imageFile.value = imageFiles.value.first;
                    opacity.value = 0.6;
                    if (selectedBg.value != null) {
                      selectedBg.value = null;
                    }
                  }
                }
              },
              color: imageFile.value == null
                  ? Get.theme.colorScheme.onSurfaceVariant
                  : Get.theme.colorScheme.tertiaryFixed,
              icon: const Icon(Icons.add_photo_alternate_outlined),
            );
          }),
        ],
      ),
    );
  }
}
