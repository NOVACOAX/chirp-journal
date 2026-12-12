import 'dart:async';
import 'dart:io';

import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/widgets/clips/movie_maker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';

/// Plays a finished movie with Save to phone and Share. The movie lives in
/// the cache and is deleted when this closes; the gallery copy is the one
/// that's kept.
class MoviePreviewScreen extends StatefulWidget {
  const MoviePreviewScreen({
    super.key,
    required this.path,
    required this.workDir,
  });

  final String path;
  final String workDir;

  @override
  State<MoviePreviewScreen> createState() => _MoviePreviewScreenState();
}

class _MoviePreviewScreenState extends State<MoviePreviewScreen> {
  late final VideoPlayerController _player = VideoPlayerController.file(
    File(widget.path),
  );
  bool _saved = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _player.initialize().then((_) {
      if (!mounted) return;
      _player
        ..setLooping(true)
        ..play();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _player.dispose();
    unawaited(deleteMovieFiles(widget.path, widget.workDir));
    super.dispose();
  }

  void _say(String text) => ScaffoldMessenger.maybeOf(
    context,
  )?.showSnackBar(SnackBar(content: Text(text)));

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      if (!await Gal.hasPermission(toAlbum: true) &&
          !await ExternalActivity.run(
            () => Gal.requestPermission(toAlbum: true),
          )) {
        _say('Chirp needs access to your photos to save the movie.');
        return;
      }
      await Gal.putVideo(widget.path, album: 'Chirp Journal');
      if (mounted) setState(() => _saved = true);
      _say('Saved to the Chirp Journal album.');
    } catch (e) {
      if (kDebugMode) print('Saving the movie failed: $e');
      _say("Couldn't save the movie.");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _share() async {
    await ExternalActivity.run(
      () => Share.shareXFiles([XFile(widget.path, mimeType: 'video/mp4')]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ready = _player.value.isInitialized;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Your movie'),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: ready
                    ? GestureDetector(
                        onTap: () => setState(
                          () => _player.value.isPlaying
                              ? _player.pause()
                              : _player.play(),
                        ),
                        child: AspectRatio(
                          aspectRatio: _player.value.aspectRatio,
                          child: VideoPlayer(_player),
                        ),
                      )
                    : const CircularProgressIndicator(),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: _saving || _saved ? null : _save,
                      icon: Icon(_saved ? Icons.check : Icons.download),
                      label: Text(_saved ? 'Saved' : 'Save to phone'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _share,
                      icon: const Icon(Icons.share),
                      label: const Text('Share'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
