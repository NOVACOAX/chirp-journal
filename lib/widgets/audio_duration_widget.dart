import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/services/functions.dart';

/// The `AudioDurationWidget` class in Dart is a StatefulWidget that displays the duration of an audio
/// file specified by a link with customizable text decoration.
class AudioDurationWidget extends StatefulWidget {
  final String link;
  final TextStyle decoration;

  const AudioDurationWidget({
    super.key,
    required this.link,
    required this.decoration,
  });

  @override
  State<AudioDurationWidget> createState() => _AudioDurationWidgetState();
}

class _AudioDurationWidgetState extends State<AudioDurationWidget> {
  final AudioPlayer audioPlayer = AudioPlayer();
  late StreamSubscription<Duration>? durationChangedSubscription;
  Duration duration = Duration.zero;

  @override
  void initState() {
    super.initState();
    // if (currentAudioPlayer.value != audioPlayer) {
    //   audioPlayer.pause();
    // }

    setAudio();
    durationChangedSubscription = audioPlayer.onDurationChanged.listen((
      newDuration,
    ) {
      setState(() {
        duration = newDuration;
      });
    });
  }

  Future setAudio() async {
    // * A vault voice note still being decrypted: wait for it.
    final name = p.basename(widget.link);
    if (VaultMediaQueue.isPending(name)) await VaultMediaQueue.ready(name);
    if (!mounted) return;
    try {
      await audioPlayer.setSourceUrl(widget.link);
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
  void dispose() {
    super.dispose();
    durationChangedSubscription?.cancel();
    audioPlayer.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      AppFunctions().formatDuration(duration: duration),
      style: widget.decoration,
      maxLines: 1,
    );
  }
}
