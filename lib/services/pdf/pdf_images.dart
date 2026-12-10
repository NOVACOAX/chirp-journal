import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

/// A photo ready for a PDF: at most [longEdge] pixels on its long side,
/// re-encoded as JPEG. Null when the file is missing or can't be decoded,
/// so one bad photo never stops an export.
Future<Uint8List?> printablePhoto(File f, {int longEdge = 1600}) async {
  try {
    if (!await f.exists()) return null;
    final bytes = await f.readAsBytes();
    // * Read the size first so the decode itself is already scaled down:
    // * a full-size 50 MP decode would take hundreds of MB.
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final w = descriptor.width, h = descriptor.height;
    final scale = math.min(1.0, longEdge / math.max(w, h));
    final codec = await descriptor.instantiateCodec(
      targetWidth: (w * scale).round(),
      targetHeight: (h * scale).round(),
    );
    final frame = await codec.getNextFrame();
    final image = frame.image;
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    final outW = image.width, outH = image.height;
    image.dispose();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    if (rgba == null) return null;
    return compute(_encodeJpeg, (rgba.buffer.asUint8List(), outW, outH));
  } catch (_) {
    return null;
  }
}

Uint8List _encodeJpeg((Uint8List, int, int) raw) {
  final (pixels, w, h) = raw;
  final image = img.Image.fromBytes(
    width: w,
    height: h,
    bytes: pixels.buffer,
    numChannels: 4,
  );
  return img.encodeJpg(image, quality: 82);
}

final Map<int, Uint8List?> _faces = {};

/// Nib's close-up face for mood [score] as a PNG, drawn on a soft tint of
/// the mood's colour. Cached per score.
Future<Uint8List?> nibFacePng(int score, {int size = 96}) async {
  if (_faces.containsKey(score)) return _faces[score];
  final mood = moodScore(score);
  if (mood == null) return null;
  try {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final side = size.toDouble();
    final color = mood.color(Brightness.light);
    canvas.drawCircle(
      Offset(side / 2, side / 2),
      side / 2,
      Paint()..color = moodTint(color, const Color(0xFFFFFFFF)),
    );
    final inset = side * 0.08;
    canvas.save();
    canvas.translate(inset, inset);
    NibMascot.paintStill(canvas, Size.square(side - inset * 2), mood.face);
    canvas.restore();
    final image = await recorder.endRecording().toImage(size, size);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return _faces[score] = png?.buffer.asUint8List();
  } catch (_) {
    return null;
  }
}
