import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/widgets/rotating_avatar_widget.dart';

/// The `AudioPlayerWidget` class is a widget that allows for playing audio from a
/// specified URL with playback controls and progress tracking.
class AudioPlayerWidget extends StatefulWidget {
  final String link;

  const AudioPlayerWidget({required this.link, super.key});

  @override
  State<AudioPlayerWidget> createState() => _AudioPlayerWidgetState();
}

class _AudioPlayerWidgetState extends State<AudioPlayerWidget> {
  final AudioPlayer audioPlayer = AudioPlayer();
  late StreamSubscription<PlayerState> playerStateSubscription;
  late StreamSubscription<Duration>? durationChangedSubscription;
  late StreamSubscription<Duration>? positionChangedSubscription;
  bool isPlaying = false;
  Duration duration = Duration.zero;
  Duration position = Duration.zero;
  bool isCompleted = false;

  @override
  void initState() {
    super.initState();
    setAudio();

    playerStateSubscription = audioPlayer.onPlayerStateChanged.listen((state) {
      setState(() {
        isPlaying = state == PlayerState.playing;
        if (state == PlayerState.completed) {
          isCompleted = true;
          position = Duration.zero;
          // audioPlayer.seek(Duration.zero);
        }
      });
    });

    durationChangedSubscription = audioPlayer.onDurationChanged.listen((
      newDuration,
    ) {
      setState(() {
        duration = newDuration;
      });
    });

    positionChangedSubscription = audioPlayer.onPositionChanged.listen((
      newPosition,
    ) {
      setState(() {
        position = newPosition;
      });
    });
  }

  Future setAudio() async {
    try {
      await audioPlayer.setSourceUrl(widget.link);
    } on StateError catch (e) {
      if (kDebugMode) {
        print("StateError occurred: $e");
      }
    } catch (e) {
      if (kDebugMode) {
        print("An unexpected error occurred: $e");
      }
    }
  }

  @override
  void dispose() {
    super.dispose();
    audioPlayer.stop();
    playerStateSubscription.cancel();
    durationChangedSubscription?.cancel();
    positionChangedSubscription?.cancel();
    audioPlayer.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              RotatingAvatar(isPlaying: isPlaying),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 5.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(0.0),
                        child: Slider(
                          min: 0,
                          max: duration.inSeconds.toDouble(),
                          value: position.inSeconds.toDouble(),
                          inactiveColor: Get.theme.colorScheme.onSurfaceVariant,
                          onChanged: (value) async {
                            final newPosition = Duration(
                              seconds: value.toInt(),
                            );
                            await audioPlayer.seek(newPosition);
                          },
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            AppFunctions().formatDuration(duration: position),
                            style: Get.theme.textTheme.labelMedium?.copyWith(
                              color: Get.theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            AppFunctions().formatDuration(duration: duration),
                            style: Get.theme.textTheme.labelMedium?.copyWith(
                              color: Get.theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              IconButton(
                onPressed: () async {
                  if (isPlaying) {
                    await audioPlayer.pause();
                  } else {
                    if (isCompleted) {
                      await audioPlayer.stop();
                      setState(() {
                        isCompleted = false;
                      });
                      await audioPlayer.play(UrlSource(widget.link));
                    } else {
                      await audioPlayer.resume();
                    }
                  }
                },
                padding: const EdgeInsets.all(2),
                icon: Icon(
                  isPlaying ? Icons.pause : Icons.play_arrow,
                  size: 40,
                  color: Get.theme.colorScheme.onTertiaryContainer,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
