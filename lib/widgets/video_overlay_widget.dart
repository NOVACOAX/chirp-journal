import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:video_player/video_player.dart';

/// The `BasicOverlayWidget` class in Dart is a widget that provides overlay controls for a video
/// player, including play/pause functionality and progress indicators.
class BasicOverlayWidget extends StatefulWidget {
  final VideoPlayerController controller;
  final String link;
  final bool isThumbnail;

  const BasicOverlayWidget({
    super.key,
    required this.controller,
    required this.link,
    this.isThumbnail = false,
  });

  @override
  State<BasicOverlayWidget> createState() => _BasicOverlayWidgetState();
}

class _BasicOverlayWidgetState extends State<BasicOverlayWidget>
    with SingleTickerProviderStateMixin {
  RxBool isPlaying = false.obs;
  bool isDownloading = false;
  late AnimationController _animationController;
  // late Animation<double> _fadeAnimation;
  bool _showOverlay = true;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 100),
      vsync: this,
    );
    // _fadeAnimation =
    Tween<double>(begin: 0.50, end: 0.0).animate(_animationController);

    widget.controller.addListener(() {
      if (widget.controller.value.isPlaying) {
        _showOverlay = true;
        _animationController.forward(from: 0.0);
        Future.delayed(const Duration(seconds: 1)).then((_) {
          if (widget.controller.value.isPlaying) {
            setState(() {
              _showOverlay = false;
            });
            _animationController.reverse();
          }
        });
      }
    });
  }

  @override
  void dispose() {
    widget.controller.pause();
    _animationController.dispose();
    widget.controller.removeListener(() {});
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isThumbnail == false) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          if (widget.controller.value.isPlaying) {
            widget.controller.pause();
            setState(() {
              isPlaying.value = false;
              _showOverlay = true;
            });
            _animationController.forward(from: 0.0);
          } else {
            widget.controller.play();
            setState(() {
              isPlaying.value = true;
              _showOverlay = true;
            });
            _animationController.forward(from: 0.0);
            Future.delayed(const Duration(seconds: 1)).then((_) {
              if (widget.controller.value.isPlaying) {
                setState(() {
                  _showOverlay = false;
                });
                _animationController.reverse();
              }
            });
          }
        },
        child: Obx(() {
          Duration duration = widget.controller.value.duration;
          Duration currentTime = widget.controller.value.position;
          String formattedDuration = AppFunctions().formatDuration(
            duration: duration,
          );
          String formattedCurrentTime = AppFunctions().formatDuration(
            duration: currentTime,
          );

          return Stack(
            children: <Widget>[
              AnimatedOpacity(
                opacity: _showOverlay ? 1.0 : 0.0,
                duration: _animationController.duration!,
                child: Container(
                  alignment: Alignment.center,
                  color: Colors.black26,
                  child: Icon(
                    isPlaying.value ? Icons.pause : Icons.play_arrow,
                    color: Colors.white,
                    size: 60,
                  ),
                ),
              ),
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: AnimatedOpacity(
                  opacity: _showOverlay ? 1.0 : 0.0,
                  duration: _animationController.duration!,
                  child: Container(
                    color: Colors.black38,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            formattedCurrentTime,
                            style: Get.theme.textTheme.labelMedium?.copyWith(
                              color: Colors.white70,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(left: 4.0),
                            child: VideoProgressIndicator(
                              widget.controller,
                              allowScrubbing: true,
                              colors: VideoProgressColors(
                                playedColor: Get.theme.colorScheme.primary
                                    .withValues(alpha: 0.8),
                                bufferedColor: Get.theme.colorScheme.secondary
                                    .withValues(alpha: 0.2),
                                backgroundColor: Get.theme.colorScheme.secondary
                                    .withValues(alpha: 0.3),
                              ),
                              padding: const EdgeInsets.symmetric(vertical: 3),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            formattedDuration,
                            style: Get.theme.textTheme.labelMedium?.copyWith(
                              color: Colors.white70,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        }),
      );
    } else {
      return Container(
        alignment: Alignment.center,
        color: Colors.black26,
        child: const Icon(Icons.play_arrow, color: Colors.white, size: 60),
      );
    }
  }
}
