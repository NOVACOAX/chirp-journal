import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/services/functions.dart';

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

  @override
  void initState() {
    super.initState();
    _generateThumbnail();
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
      return Image.file(
        _thumbnailFile!,
        fit: BoxFit.cover,
      );
    }
  }
}
