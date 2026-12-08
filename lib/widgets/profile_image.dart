import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';

/// The profile photo: a download URL for Chirp accounts, a file on the
/// phone for server accounts. Null when there is none.
ImageProvider? profileImageProvider(String? picture) {
  if (picture == null || picture.isEmpty) return null;
  if (picture.startsWith('http')) return CachedNetworkImageProvider(picture);
  return FileImage(File(picture));
}
