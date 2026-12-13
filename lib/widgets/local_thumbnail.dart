import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:path/path.dart' as p;
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/services/functions.dart';

/// Shows the cached thumbnail of a local photo, generating it if needed.
///
/// The thumbnail is requested once per [imagePath] (in initState, not build),
/// so rebuilds while scrolling don't restart the lookup or flash the spinner.
/// Thumbnails already on disk are shown in the first frame.
class LocalThumbnail extends StatefulWidget {
  const LocalThumbnail({
    super.key,
    required this.imagePath,
    this.cacheWidth,
    this.errorIconSize = 24,
    this.spinnerSize = 20,
  });

  final String imagePath;

  /// Decode width in pixels; omit to decode the thumbnail at full size.
  final int? cacheWidth;
  final double errorIconSize;
  final double spinnerSize;

  @override
  State<LocalThumbnail> createState() => _LocalThumbnailState();
}

class _LocalThumbnailState extends State<LocalThumbnail> {
  File? _file;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(LocalThumbnail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imagePath != widget.imagePath) _load();
  }

  void _load() {
    final path = widget.imagePath;
    _failed = false;
    // * A vault photo still being decrypted: wait for it, then load.
    final name = p.basename(path);
    if (VaultMediaQueue.isPending(name)) {
      _file = null;
      VaultMediaQueue.ready(name).then((_) {
        if (mounted && widget.imagePath == path) setState(_load);
      });
      return;
    }
    _file = AppFunctions().readyThumbnail(path);
    if (_file != null) return;
    AppFunctions()
        .thumbnail(path)
        .then(
          (file) {
            if (mounted && widget.imagePath == path) {
              setState(() => _file = file);
            }
          },
          onError: (Object _) {
            if (mounted && widget.imagePath == path) {
              setState(() => _failed = true);
            }
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    final file = _file;
    if (file != null) {
      return Image.file(
        file,
        fit: BoxFit.cover,
        cacheWidth: widget.cacheWidth,
        gaplessPlayback: true,
        errorBuilder: (context, error, stack) => _errorIcon(),
      );
    }
    if (_failed) return _errorIcon();
    return Center(
      child: SizedBox(
        width: widget.spinnerSize,
        height: widget.spinnerSize,
        child: const CircularProgressIndicator(strokeWidth: 2),
      ),
    );
  }

  Widget _errorIcon() => Center(
    child: Icon(
      Icons.photo,
      size: widget.errorIconSize,
      color: Get.theme.colorScheme.onTertiaryContainer,
    ),
  );
}
