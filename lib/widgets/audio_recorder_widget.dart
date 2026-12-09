import 'dart:async';
import 'dart:io';

import 'package:audio_waveforms/audio_waveforms.dart';
import 'package:audioplayers/audioplayers.dart' as player;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:audio_waveforms/audio_waveforms.dart' as wave_form;

/// The `AudioRecorderWidget` class in Dart is a stateful widget that allows recording audio, displaying
/// the recording duration and waveform, and providing controls for recording, playing, saving, and
/// canceling audio recordings.
class AudioRecorderWidget extends StatefulWidget {
  const AudioRecorderWidget({super.key});

  @override
  State<AudioRecorderWidget> createState() => _AudioRecorderWidgetState();
}

class _AudioRecorderWidgetState extends State<AudioRecorderWidget> {
  final RecorderController recorderController = RecorderController();
  final player.AudioPlayer audioPlayer = player.AudioPlayer();
  late StreamSubscription<player.PlayerState> playerStateSubscription;
  Duration recordingDuration = Duration.zero;
  bool isRecording = false;
  bool isPlaying = false;

  File? file;

  /// Set when the take is handed back. Any other take (cancelled, too
  /// short, or recorded over) is deleted from the cache.
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    recorderController.onCurrentDuration.listen((duration) {
      setState(() {
        recordingDuration = duration;
      });
    });
    playerStateSubscription = audioPlayer.onPlayerStateChanged.listen((state) {
      setState(() {
        isPlaying = state == player.PlayerState.playing;
      });
    });
  }

  @override
  void dispose() {
    final take = file;
    if (!_saved && take != null) AppFunctions().deleteTempCopy(take);
    recorderController.dispose();
    audioPlayer.stop();
    playerStateSubscription.cancel();
    super.dispose();
  }

  Future setAudio() async {
    try {
      if (file != null) {
        await audioPlayer.setSourceUrl(file!.path);
      }
    } on StateError catch (e) {
      // * Handle the StateError exception
      if (kDebugMode) {
        print("StateError occurred: $e");
      }
    } catch (e) {
      // * Handle any other exceptions
      if (kDebugMode) {
        print("An unexpected error occurred: $e");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      height: 140,
      margin: const EdgeInsets.only(top: 8.0),
      padding: const EdgeInsets.all(10),
      child: RepaintBoundary(
        child: Column(
          children: [
            Row(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 7.0),
                  child: Text(
                    AppFunctions().formatDuration(duration: recordingDuration),
                    style: Get.theme.textTheme.labelMedium?.copyWith(
                      color: Get.theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder:
                        (BuildContext context, BoxConstraints constraints) {
                          recorderController.updateFrequency = const Duration(
                            milliseconds: 120,
                          );
                          return wave_form.AudioWaveforms(
                            size: Size(constraints.maxWidth, 60.0),
                            recorderController: recorderController,
                            enableGesture: false,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6.0,
                            ),
                            waveStyle: wave_form.WaveStyle(
                              waveColor: Get.theme.colorScheme.onSurfaceVariant,
                              spacing: 8.0,
                              waveThickness: 4.0,
                              scaleFactor: 40.0,
                              extendWaveform: true,
                              showMiddleLine: false,
                            ),
                          );
                        },
                  ),
                ),
                GestureDetector(
                  onLongPressStart: (content) async {
                    if (await recorderController.checkPermission()) {
                      setState(() {
                        isRecording = true;
                      });
                      await recorderController.record(
                        androidEncoder: AndroidEncoder.amr_wb,
                      );
                      if (kDebugMode) {
                        print('long press start ');
                      }
                    }
                  },
                  onLongPressEnd: (content) async {
                    if (await AppFunctions().requestPermission(
                          permissions: [Permission.microphone],
                        ) ==
                        true) {
                      final path = await recorderController.stop();
                      if (path != null &&
                          recorderController.recordedDuration >
                              const Duration(seconds: 1)) {
                        final previous = file;
                        setState(() {
                          file = File(path);
                          setAudio();
                        });
                        if (previous != null && previous.path != path) {
                          AppFunctions().deleteTempCopy(previous);
                        }
                      } else if (path != null && path != file?.path) {
                        AppFunctions().deleteTempCopy(File(path));
                      }
                      setState(() {
                        isRecording = false;
                      });
                      if (kDebugMode) {
                        print('long press end');
                      }
                    }
                  },
                  child:
                      recorderController.recordedDuration >
                              const Duration(seconds: 1) &&
                          !isRecording
                      ? InkWell(
                          onTap: () async {
                            if (isPlaying) {
                              await audioPlayer.pause();
                            } else {
                              // currentAudioPlayer.value = audioPlayer;
                              await audioPlayer.resume();
                            }
                            // Get.back(result: file); // * Return the file or null
                          },
                          child: CircleAvatar(
                            radius: 23,
                            backgroundColor: Get.theme.colorScheme.secondary,
                            child: Icon(
                              isPlaying ? Icons.pause : Icons.play_arrow,
                              color: Get.theme.colorScheme.onSecondary,
                            ),
                          ),
                        )
                      : CircleAvatar(
                          radius: isRecording == false ? 23 : 30,
                          backgroundColor: Get.theme.colorScheme.secondary,
                          child: Icon(
                            Icons.mic,
                            color: Get.theme.colorScheme.onSecondary,
                          ),
                        ),
                ),
              ],
            ),
            const Spacer(),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: () {
                    Navigator.of(Get.overlayContext!).pop();
                  },
                  child: const Text('Cancel'),
                ),
                const SizedBox(width: 6),
                FilledButton(
                  onPressed: () {
                    if (recorderController.recordedDuration >
                            const Duration(seconds: 1) &&
                        !isRecording) {
                      _saved = true;
                      Get.back(result: file);
                    }
                  },
                  child: const Text('Save'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
