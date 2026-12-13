import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:get/get.dart';
import 'package:flutter/material.dart';
import 'package:chirp_journal/widgets/vault/vault_lock_icon.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/services/quill_json.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/audio_duration_widget.dart';
import 'package:chirp_journal/widgets/local_thumbnail.dart';
import 'package:chirp_journal/widgets/mood/mood_face.dart';
import 'package:chirp_journal/widgets/video_thumbnail_widget.dart';

class EntryListWidget extends StatelessWidget {
  final JournalModel entry;
  final bool isSmall;
  final bool selected;
  const EntryListWidget({
    super.key,
    required this.entry,
    this.isSmall = false,
    this.selected = false,
  });

  @override
  Widget build(BuildContext context) {
    final QuillController controller = QuillController.basic();
    controller.document = quillDocumentFromJsonString(entry.json);
    var mediaCount =
        (entry.audio?.length ?? 0) +
        (entry.images?.length ?? 0) +
        (entry.videos?.length ?? 0);
    return ListTile(
      selected: selected,
      selectedTileColor: Get.theme.colorScheme.surfaceContainerHighest,
      mouseCursor: MouseCursor.defer,
      visualDensity: const VisualDensity(vertical: 3),
      minVerticalPadding: 12,
      contentPadding: const EdgeInsets.fromLTRB(8.0, 0, 16.0, 0),
      // shape: RoundedRectangleBorder(
      //   borderRadius: BorderRadius.circular(8.0),
      // ),
      title: Text(
        controller.document.toPlainText(),
        overflow: TextOverflow.ellipsis,
        maxLines: 3,
        style: Get.theme.textTheme.bodyMedium,
      ),
      trailing: !isSmall && mediaCount != 0
          ? EntryListMediaIndicator(entry: entry, isSmall: isSmall)
          : null,
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4.0),
        child: Row(
          children: [
            if (entry.favorite)
              Padding(
                padding: const EdgeInsets.only(right: 4.0),
                child: ShaderMask(
                  shaderCallback: (Rect bounds) {
                    return const LinearGradient(
                      colors: [
                        Color.fromARGB(255, 164, 24, 14),
                        Color.fromARGB(255, 231, 5, 5),
                        Color.fromARGB(255, 135, 18, 12),
                        Color.fromARGB(255, 70, 9, 4),
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ).createShader(bounds);
                  },
                  child: const Icon(
                    Icons.favorite,
                    color: Colors
                        .white, // * The icon color should be white to blend with the gradient
                    size: 16,
                  ),
                ),
              ),
            if (entry.labels?.isNotEmpty ?? false)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 1.0),
                  child: Text(
                    entry.labels!.map((label) {
                      return '$label${entry.labels!.last != label ? "," : ""} ';
                    }).join(),
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: Get.theme.textTheme.labelMedium?.copyWith(
                      color: Get.theme.colorScheme.tertiary,
                    ),
                  ),
                ),
              ),
            Expanded(
              child: Text(
                '${(entry.labels?.isNotEmpty ?? false) && (entry.address != null) ? " |" : ""}'
                '${entry.address != null ? " ${entry.address}" : ""}',
                maxLines: 1,
                overflow: TextOverflow.fade,
                style: Get.theme.textTheme.labelMedium!.copyWith(
                  color: Get.theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            // const Spacer(),
            const SizedBox(width: 8.0),
            _EntryMoodMark(entry: entry),
            EntryKindMark(entry: entry),
            Text(
              AppFunctions().formatFirebaseTimestamp(
                Timestamp.fromDate(entry.timestamp!),
                TimeFormatType.time,
              ),
              maxLines: 1,
              overflow: TextOverflow.fade,
              style: Get.theme.textTheme.labelMedium!.copyWith(
                color: Get.theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
      leading: isSmall && mediaCount != 0
          ? EntryListMediaIndicator(entry: entry, isSmall: isSmall)
          : !isSmall
          ? SizedBox(
              width: 56,
              height: 60,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    AppFunctions().formatFirebaseTimestamp(
                      Timestamp.fromDate(entry.timestamp!),
                      TimeFormatType.day,
                    ),
                    style: Get.theme.textTheme.titleSmall!.copyWith(
                      color: Get.theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    AppFunctions().formatFirebaseTimestamp(
                      Timestamp.fromDate(entry.timestamp!),
                      TimeFormatType.date,
                    ),
                    style: Get.theme.textTheme.headlineLarge,
                  ),
                ],
              ),
            )
          : null,
    );
  }
}

/// A small mark before the time: Nib's face for a scored entry, or a dot in
/// the feeling's colour when the entry only has feelings. Nothing otherwise.
/// Small flame for a rant, cup for tea; nothing for a normal entry. A lock
/// after it for an entry in the vault.
class EntryKindMark extends StatelessWidget {
  const EntryKindMark({super.key, required this.entry, this.color, this.size});

  final JournalModel entry;
  final Color? color;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final icon = entry.isRant
        ? Icons.local_fire_department_outlined
        : entry.isTea
        ? Icons.emoji_food_beverage_outlined
        : null;
    final tint = color ?? Theme.of(context).colorScheme.onSurfaceVariant;
    final kind = icon == null
        ? null
        : Semantics(
            label: entry.isRant ? 'Rant' : 'Tea',
            excludeSemantics: true,
            child: Padding(
              padding: const EdgeInsets.only(right: 6.0),
              child: Icon(icon, size: size ?? 18, color: tint),
            ),
          );
    if (!entry.inVault) return kind ?? const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?kind,
        Padding(
          padding: const EdgeInsets.only(right: 6.0),
          child: VaultLockIcon(size: (size ?? 18) - 2, color: tint),
        ),
      ],
    );
  }
}

class _EntryMoodMark extends StatelessWidget {
  const _EntryMoodMark({required this.entry});

  final JournalModel entry;

  @override
  Widget build(BuildContext context) {
    final word = moodWord(entry);
    final color = moodColor(entry, Theme.of(context).brightness);
    if (word == null || color == null) return const SizedBox.shrink();
    final scored = moodScore(entry.mood) != null;
    return Semantics(
      label: 'Mood: $word',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(right: 6.0),
        child: scored
            ? MoodFace(score: entry.mood!, size: 20)
            : Container(
                key: const ValueKey('mood-dot'),
                width: 12,
                height: 12,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
      ),
    );
  }
}

class EntryListMediaIndicator extends StatefulWidget {
  final JournalModel entry;
  final bool isSmall;

  const EntryListMediaIndicator({
    super.key,
    required this.entry,
    this.isSmall = false,
  });

  @override
  State<EntryListMediaIndicator> createState() =>
      _EntryListMediaIndicatorState();
}

class _EntryListMediaIndicatorState extends State<EntryListMediaIndicator> {
  ThumbnailWidget? videoThumb;
  Uri? uri;
  bool isUrl = false;

  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    double size = widget.isSmall ? 56 : 72;
    var mediaCount =
        (widget.entry.audio?.length ?? 0) +
        (widget.entry.images?.length ?? 0) +
        (widget.entry.videos?.length ?? 0);
    var mediaPath = Rx<String?>(null);
    if (mediaCount == 0) {
      return const SizedBox.shrink();
    } else {
      return RepaintBoundary(
        child: Obx(key: Key(widget.entry.id!), () {
          if (widget.entry.images?.isNotEmpty ?? false) {
            mediaPath.value = AppFunctions().getFilePath(
              type: Filetype.image,
              name: widget.entry.images?.first ?? '',
            );
            uri = Uri.tryParse(mediaPath.value ?? '');
          } else if (widget.entry.videos?.isNotEmpty ?? false) {
            mediaPath.value = AppFunctions().getFilePath(
              type: Filetype.video,
              name: widget.entry.videos?.first ?? '',
            );
            videoThumb = ThumbnailWidget(
              videoPath: mediaPath.value ?? '',
              height: size,
              aspectRatio: 1 / 1,
            );
            uri = Uri.tryParse(mediaPath.value ?? '');
          } else if (widget.entry.audio?.isNotEmpty ?? false) {
            mediaPath.value = AppFunctions().getFilePath(
              type: Filetype.audio,
              name: widget.entry.audio?.first ?? '',
            );
            uri = Uri.tryParse(mediaPath.value ?? '');
          }
          isUrl = uri != null && uri!.hasScheme && uri!.host.isNotEmpty;

          return ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: size,
              width: size,
              color: Get.theme.colorScheme.tertiaryContainer,
              child: Stack(
                children: [
                  if (widget.entry.images?.isNotEmpty ?? false)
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
                                  color:
                                      Get.theme.colorScheme.onTertiaryContainer,
                                  size: 30,
                                ),
                              ),
                              fit: BoxFit.cover,
                              memCacheHeight: 400,
                              memCacheWidth: 400,
                            )
                          : LocalThumbnail(
                              imagePath: mediaPath.value ?? '',
                              cacheWidth: 400,
                            ),
                    )
                  else if (widget.entry.videos?.isNotEmpty ?? false)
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
                          child: Icon(
                            Icons.movie,
                            color: Colors.white,
                            size: 15,
                          ),
                        ),
                      ],
                    )
                  else if (widget.entry.audio?.isNotEmpty ?? false)
                    Stack(
                      children: [
                        Positioned(
                          top: 4,
                          left: 4,
                          child: Icon(
                            Icons.multitrack_audio,
                            size: 15,
                            color: Get.theme.colorScheme.onTertiaryContainer,
                          ),
                        ),
                        Positioned(
                          bottom: 5,
                          right: 5,
                          child: AudioDurationWidget(
                            link: mediaPath.value ?? '',
                            decoration: Get.theme.textTheme.labelMedium!
                                .copyWith(
                                  color:
                                      Get.theme.colorScheme.onTertiaryContainer,
                                ),
                          ),
                        ),
                      ],
                    ),
                  if (mediaCount > 1)
                    Positioned(
                      top: 0,
                      right: 0,
                      left: 0,
                      bottom: 0,
                      child: Container(
                        color: Colors.black.withValues(alpha: 0.4),
                        child: Center(
                          child: Text(
                            '$mediaCount',
                            style: widget.isSmall
                                ? Get.theme.textTheme.displaySmall?.copyWith(
                                    color: const Color.fromARGB(
                                      248,
                                      255,
                                      255,
                                      255,
                                    ),
                                  )
                                : Get.theme.textTheme.displayMedium?.copyWith(
                                    color: const Color.fromARGB(
                                      248,
                                      255,
                                      255,
                                      255,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        }),
      );
    }
  }
}
