import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/widgets/dictation/dictation_bar.dart';

class JournalPrimaryToolbar extends StatefulWidget {
  final double toolbarHeight;
  final String? entryId;
  final QuillController controller;
  final void Function() toggleShowTextFormat;

  /// The editor's dictation; shows the mic when given.
  final DictationSession? dictation;

  const JournalPrimaryToolbar({
    this.dictation,
    super.key,
    this.toolbarHeight = 50,
    required this.controller,
    this.entryId,
    required this.toggleShowTextFormat,
  });

  @override
  State<JournalPrimaryToolbar> createState() => _JournalPrimaryToolbarState();
}

class _JournalPrimaryToolbarState extends State<JournalPrimaryToolbar> {
  late Rx<JournalModel?> entry;

  @override
  void initState() {
    super.initState();
    findEntryAndMedia();
  }

  void findEntryAndMedia() {
    entry = Rx<JournalModel?>(null);

    if (widget.entryId?.isNotEmpty ?? false) {
      entry.value = findEntry(widget.entryId!);
      if (entry.value == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          Navigator.of(Get.overlayContext!).pop();
          DialogHelper.errorSnackBar(top: true, body: 'Entry not found');
        });
      }
    } else {
      entry.value = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Navigator.of(Get.overlayContext!).pop();
        DialogHelper.errorSnackBar(top: true, body: 'Entry not found');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return Container(
      color: Colors.transparent,
      height: widget.toolbarHeight,
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        scrollDirection: Axis.horizontal,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            QuillToolbarCustomButton(
              controller: controller,
              options: QuillToolbarCustomButtonOptions(
                icon: Icon(
                  Icons.close,
                  color: Get.theme.colorScheme.onSurfaceVariant,
                ),
                onPressed: () {
                  widget.toggleShowTextFormat();
                },
              ),
            ),
            if (widget.dictation != null)
              DictationMicButton(session: widget.dictation!, size: 18),
            QuillToolbarHistoryButton(
              controller: controller,
              isUndo: true,
              options: const QuillToolbarHistoryButtonOptions(iconSize: 15),
            ),
            QuillToolbarHistoryButton(
              controller: controller,
              isUndo: false,
              options: const QuillToolbarHistoryButtonOptions(iconSize: 15),
            ),
            VerticalDivider(
              color: Get.theme.colorScheme.outline,
              thickness: 1,
              indent: 10,
              endIndent: 10,
            ),
            QuillToolbarToggleStyleButton(
              attribute: Attribute.bold,
              controller: controller,
              options: const QuillToolbarToggleStyleButtonOptions(
                // fillColor: Colors.transparent,
                iconData: Icons.format_bold,
                iconSize: 15,
              ),
            ),
            QuillToolbarToggleStyleButton(
              attribute: Attribute.italic,
              controller: controller,
              options: const QuillToolbarToggleStyleButtonOptions(
                iconData: Icons.format_italic,
                iconSize: 15,
              ),
            ),
            QuillToolbarToggleStyleButton(
              attribute: Attribute.underline,
              controller: controller,
              options: const QuillToolbarToggleStyleButtonOptions(
                iconData: Icons.format_underline,
                iconSize: 15,
              ),
            ),
            QuillToolbarClearFormatButton(
              controller: controller,
              options: const QuillToolbarClearFormatButtonOptions(
                iconData: Icons.format_clear,
                iconSize: 15,
              ),
            ),
            VerticalDivider(
              indent: 12,
              endIndent: 12,
              color: Get.theme.colorScheme.outline,
            ),
            QuillToolbarColorButton(
              controller: controller,
              isBackground: false,
              options: const QuillToolbarColorButtonOptions(iconSize: 15),
            ),
            QuillToolbarCustomButton(
              controller: controller,
              options: QuillToolbarCustomButtonOptions(
                icon: Icon(
                  Icons.format_size,
                  color: Get.theme.colorScheme.onSurfaceVariant,
                ),
                onPressed: () async {
                  final RenderBox button =
                      context.findRenderObject() as RenderBox;
                  final RenderBox overlay =
                      Overlay.of(context).context.findRenderObject()
                          as RenderBox;
                  final Rect buttonRect =
                      button.localToGlobal(Offset.zero, ancestor: overlay) &
                      button.size;
                  const double menuHeight =
                      (6 * 48.0) + 16; // * height of 6 PopupMenuItems
                  final double buttonHeight = buttonRect.height;
                  final double offsetY = -menuHeight - buttonHeight;
                  final Rect menuRect = Rect.fromLTRB(
                    buttonRect.left,
                    buttonRect.bottom + offsetY,
                    buttonRect.right,
                    buttonRect.bottom,
                  );
                  final int? value = await showMenu<int>(
                    context: context,
                    position: RelativeRect.fromRect(
                      menuRect,
                      Offset.zero & overlay.size,
                    ),
                    items: [
                      const PopupMenuItem<int>(
                        value: 1,
                        child: Text('Header 1'),
                      ),
                      const PopupMenuItem<int>(
                        value: 2,
                        child: Text('Header 2'),
                      ),
                      const PopupMenuItem<int>(
                        value: 3,
                        child: Text('Header 3'),
                      ),
                      const PopupMenuItem<int>(
                        value: 4,
                        child: Text('Header 4'),
                      ),
                      const PopupMenuItem<int>(
                        value: 5,
                        child: Text('Header 5'),
                      ),
                      const PopupMenuItem<int>(value: 0, child: Text('Normal')),
                    ],
                  );
                  if (value != null) {
                    if (value == 1) {
                      controller.formatSelection(Attribute.h1);
                    } else if (value == 2) {
                      controller.formatSelection(Attribute.h2);
                    } else if (value == 3) {
                      controller.formatSelection(Attribute.h3);
                    } else if (value == 4) {
                      controller.formatSelection(Attribute.h4);
                    } else if (value == 5) {
                      controller.formatSelection(Attribute.h5);
                    } else if (value == 0) {
                      controller.formatSelection(Attribute.header);
                    }
                  }
                },
              ),
            ),
            VerticalDivider(
              indent: 12,
              endIndent: 12,
              color: Get.theme.colorScheme.outline,
            ),
            QuillToolbarToggleStyleButton(
              attribute: Attribute.ol,
              controller: controller,
              options: const QuillToolbarToggleStyleButtonOptions(
                iconData: Icons.format_list_numbered,
                iconSize: 15,
              ),
            ),
            QuillToolbarToggleStyleButton(
              attribute: Attribute.ul,
              controller: controller,
              options: const QuillToolbarToggleStyleButtonOptions(
                iconData: Icons.format_list_bulleted,
                iconSize: 15,
              ),
            ),
            QuillToolbarToggleStyleButton(
              attribute: Attribute.unchecked,
              controller: controller,
              options: const QuillToolbarToggleStyleButtonOptions(
                iconData: Icons.checklist,
                iconSize: 15,
              ),
            ),
            QuillToolbarToggleStyleButton(
              attribute: Attribute.codeBlock,
              controller: controller,
              options: const QuillToolbarToggleStyleButtonOptions(
                iconData: Icons.code,
                iconSize: 15,
              ),
            ),
            QuillToolbarToggleStyleButton(
              attribute: Attribute.blockQuote,
              controller: controller,
              options: const QuillToolbarToggleStyleButtonOptions(
                iconData: Icons.format_quote,
                iconSize: 15,
              ),
            ),
            VerticalDivider(
              indent: 12,
              endIndent: 12,
              color: Get.theme.colorScheme.outline,
            ),
            QuillToolbarCustomButton(
              controller: controller,
              options: QuillToolbarCustomButtonOptions(
                icon: Icon(
                  Icons.format_align_justify,
                  color: Get.theme.colorScheme.onSurfaceVariant,
                ),
                onPressed: () async {
                  final RenderBox button =
                      context.findRenderObject() as RenderBox;
                  final RenderBox overlay =
                      Overlay.of(context).context.findRenderObject()
                          as RenderBox;
                  final Rect buttonRect =
                      button.localToGlobal(Offset.zero, ancestor: overlay) &
                      button.size;
                  const double menuHeight =
                      (4 * 48.0) + 16; // * height of 4 PopupMenuItems
                  final double buttonHeight = buttonRect.height;
                  final double offsetY = -menuHeight - buttonHeight;
                  final Rect menuRect = Rect.fromLTRB(
                    buttonRect.left,
                    buttonRect.bottom + offsetY,
                    buttonRect.right,
                    buttonRect.bottom,
                  );
                  final int? value = await showMenu<int>(
                    context: context,
                    position: RelativeRect.fromRect(
                      menuRect,
                      Offset.zero & overlay.size,
                    ),
                    items: [
                      const PopupMenuItem<int>(
                        value: 1,
                        child: Icon(Icons.format_align_left),
                      ),
                      const PopupMenuItem<int>(
                        value: 2,
                        child: Icon(Icons.format_align_right),
                      ),
                      const PopupMenuItem<int>(
                        value: 3,
                        child: Icon(Icons.format_align_center),
                      ),
                      const PopupMenuItem<int>(
                        value: 4,
                        child: Icon(Icons.format_align_justify),
                      ),
                    ],
                  );
                  if (value != null) {
                    if (value == 1) {
                      controller.formatSelection(Attribute.leftAlignment);
                    } else if (value == 2) {
                      controller.formatSelection(Attribute.rightAlignment);
                    } else if (value == 3) {
                      controller.formatSelection(Attribute.centerAlignment);
                    } else if (value == 4) {
                      controller.formatSelection(Attribute.justifyAlignment);
                    }
                  }
                },
              ),
            ),
            QuillToolbarIndentButton(
              controller: controller,
              isIncrease: true,
              options: const QuillToolbarIndentButtonOptions(
                iconData: Icons.format_indent_increase,
                iconSize: 15,
              ),
            ),
            QuillToolbarIndentButton(
              controller: controller,
              isIncrease: false,
              options: const QuillToolbarIndentButtonOptions(
                iconData: Icons.format_indent_decrease,
                iconSize: 15,
              ),
            ),
            VerticalDivider(
              indent: 12,
              endIndent: 12,
              color: Get.theme.colorScheme.outline,
            ),
            QuillToolbarLinkStyleButton2(
              controller: controller,
              options: const QuillToolbarLinkStyleButton2Options(iconSize: 15),
            ),
            QuillToolbarSearchButton(
              controller: controller,
              options: const QuillToolbarSearchButtonOptions(iconSize: 15),
            ),
          ],
        ),
      ),
    );
  }
}
