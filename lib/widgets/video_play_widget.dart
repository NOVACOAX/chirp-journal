import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/widgets/video_overlay_widget.dart';
import 'package:video_player/video_player.dart';

/// The `VideoPlayerWidget` class is a StatefulWidget that displays a video player with optional
/// overlay and thumbnail features.
class VideoPlayerWidget extends StatefulWidget {
  final String link;
  final bool isThumbnail;
  final bool overlay;

  const VideoPlayerWidget({
    required this.link,
    this.isThumbnail = false,
    this.overlay = true,
    super.key,
  });

  @override
  State<VideoPlayerWidget> createState() => _VideoPlayerWidgetState();
}

class _VideoPlayerWidgetState extends State<VideoPlayerWidget> {
  late VideoPlayerController controller;

  @override
  void initState() {
    super.initState();
    controller = VideoPlayerController.networkUrl(Uri.parse(widget.link))
      ..setLooping(true)
      ..initialize().then((_) {
        setState(() {});
      });
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        child: controller.value.isInitialized
            ? AspectRatio(
                aspectRatio: controller.value.aspectRatio,
                child: Container(
                  alignment: Alignment.topCenter,
                  child: Center(
                    child: Stack(
                      children: <Widget>[
                        AspectRatio(
                          aspectRatio: controller.value.aspectRatio,
                          child: VideoPlayer(controller),
                        ),
                        widget.overlay == true
                            ? Positioned.fill(
                                child: BasicOverlayWidget(
                                  controller: controller,
                                  isThumbnail: widget.isThumbnail,
                                  link: widget.link,
                                ),
                              )
                            : const SizedBox(),
                      ],
                    ),
                  ),
                ),
              )
            : controller.value.hasError
                ? SizedBox(
                    height: 50,
                    width: 50,
                    child: Center(
                      child: Icon(
                        Icons.error,
                        color: Get.theme.colorScheme.onTertiaryContainer,
                      ),
                    ),
                  )
                : const SizedBox(
                    height: 150,
                    width: 150,
                    child: Center(child: CircularProgressIndicator()),
                  ),
      );
}
