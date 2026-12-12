// The one-second-a-day movie's date label and outro, drawn in Flutter and
// rendered to PNGs that the native movie code lays over the video, so they
// look the same on Android and iOS. Nib is CC BY-NC-SA (see NOTICE.md).

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;

/// How long the outro plays, and its frame rate.
const Duration outroLength = Duration(milliseconds: 2500);
const int outroFps = 30;

/// Inter, bundled for the PDF, so the movie never needs the network for its
/// font. Loaded once by [loadMovieFont].
const String movieFontFamily = 'ChirpMovieInter';

const Color _paperLight = Color(0xFFFDFCFB);
const Color _paperDark = Color(0xFF252813);
const Color _inkLight = Color(0xFF1E2010);
const Color _inkDark = Color(0xFFFDFCFB);

Future<void>? _fontLoad;

/// Loads [movieFontFamily] from the bundled Inter files. Safe to call often.
Future<void> loadMovieFont() => _fontLoad ??= () async {
  final loader = FontLoader(movieFontFamily)
    ..addFont(rootBundle.load('.assets/fonts/pdf/Inter-Regular.ttf'))
    ..addFont(rootBundle.load('.assets/fonts/pdf/Inter-Bold.ttf'));
  await loader.load();
}();

/// "12 Dec 2026".
String movieDateText(DateTime day) => DateFormat('d MMM yyyy').format(day);

/// "December 2026 · 31 seconds".
String outroLine(String rangeText, int seconds) =>
    '$rangeText · $seconds ${seconds == 1 ? 'second' : 'seconds'}';

/// 0 before [start], 1 after [end], eased in between.
double outroOpacity(double t, {required double start, required double end}) {
  if (t <= start) return 0;
  if (t >= end) return 1;
  return (t - start) / (end - start);
}

/// The date at the bottom of one clip's picture. Paint it at the size of
/// the clip's picture (not the whole frame), or through
/// [MovieFramedLabelPainter] for a whole-frame image, so the date never sits
/// on the black bars.
class MovieDateLabelPainter extends CustomPainter {
  MovieDateLabelPainter({required this.day});

  final DateTime day;

  @override
  void paint(Canvas canvas, Size size) {
    final short = math.min(size.width, size.height);
    final fontSize = short * 0.034;
    final text = TextPainter(
      text: TextSpan(
        text: movieDateText(day),
        style: TextStyle(
          fontFamily: movieFontFamily,
          fontWeight: FontWeight.w400,
          fontSize: fontSize,
          letterSpacing: fontSize * 0.02,
          color: Colors.white,
          shadows: [
            Shadow(
              color: Colors.black.withValues(alpha: 0.55),
              blurRadius: fontSize * 0.45,
              offset: Offset(0, fontSize * 0.06),
            ),
          ],
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final bottom = size.height - size.height * 0.04;
    text.paint(
      canvas,
      Offset((size.width - text.width) / 2, bottom - text.height),
    );
    text.dispose();
  }

  @override
  bool shouldRepaint(MovieDateLabelPainter old) => old.day != day;
}

/// [label] painted inside [picture], on an otherwise clear frame-sized
/// image: the movie lays it over the whole frame.
class MovieFramedLabelPainter extends CustomPainter {
  MovieFramedLabelPainter({required this.picture, required this.label});

  final Rect picture;
  final CustomPainter label;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(picture.left, picture.top);
    label.paint(canvas, picture.size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(MovieFramedLabelPainter old) =>
      old.picture != picture || old.label != label;
}

/// One frame of the outro at time [t] (0 → 1 over [outroLength]): Nib,
/// "Chirp Journal" and the range line fade in on the app's paper colour.
class MovieOutroPainter extends CustomPainter {
  MovieOutroPainter({
    required this.rangeText,
    required this.seconds,
    required this.brightness,
    required this.t,
  });

  final String rangeText;
  final int seconds;
  final Brightness brightness;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = brightness == Brightness.dark;
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = dark ? _paperDark : _paperLight,
    );
    final short = math.min(size.width, size.height);
    final ink = dark ? _inkDark : _inkLight;

    final nibSide = short * 0.34;
    final title = _text('Chirp Journal', short * 0.07, FontWeight.w700, ink);
    final line = _text(
      outroLine(rangeText, seconds),
      short * 0.034,
      FontWeight.w400,
      ink.withValues(alpha: 0.72),
    );
    final gap = short * 0.035;
    final total = nibSide + gap + title.height + gap * 0.5 + line.height;
    var y = (size.height - total) / 2;

    void fadeIn(double start, double end, void Function(double rise) draw) {
      final o = outroOpacity(t, start: start, end: end);
      if (o <= 0) return;
      final eased = Curves.easeOut.transform(o);
      canvas.saveLayer(
        Offset.zero & size,
        Paint()..color = Color.fromRGBO(0, 0, 0, eased),
      );
      draw((1 - eased) * short * 0.03);
      canvas.restore();
    }

    final nibTop = y;
    fadeIn(0.0, 0.36, (rise) {
      canvas.save();
      canvas.translate((size.width - nibSide) / 2, nibTop + rise);
      NibMascot.paintStill(
        canvas,
        Size.square(nibSide),
        NibExpression.happy,
        closeUp: false,
        outline: dark ? _paperLight : null,
      );
      canvas.restore();
    });
    y += nibSide + gap;

    final titleTop = y;
    fadeIn(0.14, 0.5, (rise) {
      title.paint(
        canvas,
        Offset((size.width - title.width) / 2, titleTop + rise),
      );
    });
    y += title.height + gap * 0.5;

    final lineTop = y;
    fadeIn(0.28, 0.64, (rise) {
      line.paint(canvas, Offset((size.width - line.width) / 2, lineTop + rise));
    });
    title.dispose();
    line.dispose();
  }

  static TextPainter _text(
    String text,
    double size,
    FontWeight weight,
    Color color,
  ) => TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: movieFontFamily,
        fontSize: size,
        fontWeight: weight,
        color: color,
        letterSpacing: weight == FontWeight.w700 ? -size * 0.01 : 0,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  bool shouldRepaint(MovieOutroPainter old) =>
      old.t != t ||
      old.rangeText != rangeText ||
      old.seconds != seconds ||
      old.brightness != brightness;
}

/// Paints [painter] at [size] (in pixels) and returns it as a PNG.
Future<Uint8List> renderToPng(CustomPainter painter, Size size) async {
  await loadMovieFont();
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  painter.paint(canvas, size);
  final image = await recorder.endRecording().toImage(
    size.width.round(),
    size.height.round(),
  );
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    return data!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}
