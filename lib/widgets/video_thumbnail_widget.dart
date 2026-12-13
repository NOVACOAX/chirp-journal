import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';

/// The `ThumbnailWidget` class is a stateful widget that displays a thumbnail image generated
/// from a video file path with loading indicators and error handling.
class ThumbnailWidget extends StatefulWidget {
  final String videoPath;
  final double height;
  final double aspectRatio;

  const ThumbnailWidget({
    super.key,
    required this.videoPath,
    required this.height,
    required this.aspectRatio,
  });

  @override
  State<ThumbnailWidget> createState() => _ThumbnailWidgetState();
}

class _ThumbnailWidgetState extends State<ThumbnailWidget> {
  File? _thumbnailFile;
  bool _isLoading = true;
  bool _hasError = false;
  Worker? _mediaWorker;

  /// A vault video not decrypted yet. Videos are decrypted only when
  /// opened, so the tile shows a plain mark instead of a frame.
  bool _sealedVideo = false;

  @override
  void initState() {
    super.initState();
    _sealedVideo = VaultMediaQueue.isPending(p.basename(widget.videoPath));
    if (_sealedVideo) return;
    _generateThumbnail();
    // A synced entry can show up before its video has downloaded. Try again
    // once sync says new media has arrived.
    if (Get.isRegistered<SyncService>()) {
      _mediaWorker = ever(SyncService.instance.mediaVersion, (_) {
        if (_thumbnailFile == null) _generateThumbnail();
      });
    }
  }

  @override
  void dispose() {
    _mediaWorker?.dispose();
    super.dispose();
  }

  Future<void> _generateThumbnail() async {
    try {
      File? thumbnail = await AppFunctions().generateThumbnail(
        videoPath: widget.videoPath,
        height: widget.height,
        aspectRatio: widget.aspectRatio,
      );
      if (mounted) {
        setState(() {
          _thumbnailFile = thumbnail;
          _hasError = false;
          _isLoading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _hasError = true;
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_sealedVideo) {
      return Center(
        child: Icon(
          Icons.videocam_outlined,
          color: Get.theme.colorScheme.onTertiaryContainer,
          size: 30,
        ),
      );
    }
    if (_isLoading) {
      return SizedBox(
        height: widget.height * 0.5,
        width: widget.height * 0.5,
        child: const Center(child: CircularProgressIndicator()),
      );
    } else if (_hasError || _thumbnailFile == null) {
      return Center(
        child: Icon(
          Icons.error,
          color: Get.theme.colorScheme.onTertiaryContainer,
          size: 30,
        ),
      );
    } else {
      return Image.file(_thumbnailFile!, fit: BoxFit.cover);
    }
  }
}
