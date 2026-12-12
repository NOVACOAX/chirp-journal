import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:chirp_journal/widgets/clips/movie_overlays.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<ui.Image> _decode(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  return (await codec.getNextFrame()).image;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async => loadMovieFont());

  test('movieDateText reads like 12 Dec 2026', () {
    expect(movieDateText(DateTime(2026, 12, 12)), '12 Dec 2026');
    expect(movieDateText(DateTime(2027, 1, 3)), '3 Jan 2027');
  });

  test('outroLine says the range and length', () {
    expect(outroLine('December 2026', 31), 'December 2026 · 31 seconds');
    expect(outroLine('12 Dec 2026', 1), '12 Dec 2026 · 1 second');
  });

  testWidgets('renders date label and outro at portrait and landscape sizes', (
    tester,
  ) async {
    for (final size in const [Size(1080, 1920), Size(1920, 1080)]) {
      final label = await tester.runAsync(
        () => renderToPng(
          MovieDateLabelPainter(day: DateTime(2026, 12, 12)),
          size,
        ),
      );
      final outro = await tester.runAsync(
        () => renderToPng(
          MovieOutroPainter(
            rangeText: 'December 2026',
            seconds: 31,
            brightness: Brightness.light,
            t: 1,
          ),
          size,
        ),
      );
      for (final png in [label!, outro!]) {
        expect(png, isNotEmpty);
        final image = (await tester.runAsync(() => _decode(png)))!;
        expect(image.width, size.width.round());
        expect(image.height, size.height.round());
      }
    }
  });

  test('date label box sits at the bottom centre of the picture', () {
    const picture = Size(1080, 607.5);
    final box = movieDateLabelBox(DateTime(2026, 12, 12), picture);
    expect(box.width, lessThan(picture.width / 2));
    expect(box.height, lessThan(picture.height / 5));
    expect(box.center.dx, closeTo(picture.width / 2, 1));
    expect(box.bottom, greaterThan(picture.height * 0.9));
    expect(box.bottom, lessThanOrEqualTo(picture.height));
    expect(box.left, greaterThanOrEqualTo(0));
  });

  testWidgets('cropped label renders at its box size', (tester) async {
    const picture = Size(1080, 1920);
    final day = DateTime(2026, 12, 12);
    final box = movieDateLabelBox(day, picture);
    final png = await tester.runAsync(
      () => renderToPng(
        MovieCroppedLabelPainter(day: day, picture: picture, box: box),
        box.size,
      ),
    );
    final image = (await tester.runAsync(() => _decode(png!)))!;
    expect(image.width, box.width.round());
    expect(image.height, box.height.round());
  });

  test('outro fades in: nothing drawn but paper at t = 0', () {
    expect(outroOpacity(0, start: 0, end: 0.4), 0);
    expect(outroOpacity(1, start: 0, end: 0.4), 1);
    expect(outroOpacity(0.2, start: 0, end: 0.4), closeTo(0.5, 1e-9));
  });

  // Mockups for review: MOVIE_MOCKUP_DIR=/path flutter test test/movie_overlays_test.dart
  final mockDir = Platform.environment['MOVIE_MOCKUP_DIR'];
  testWidgets('writes mockups', (tester) async {
    await tester.runAsync(() => writeMovieMockups(mockDir!));
  }, skip: mockDir == null);
}

/// A stand-in for a clip's picture: sky, sea, sand.
void _paintScene(Canvas canvas, Rect r) {
  canvas.drawRect(
    r,
    Paint()
      ..shader = ui.Gradient.linear(
        r.topCenter,
        r.bottomCenter,
        const [
          Color(0xFF7FB8E0),
          Color(0xFFF4D9A8),
          Color(0xFF3B7A9C),
          Color(0xFFE8CF9C),
        ],
        const [0, 0.45, 0.6, 1],
      ),
  );
  canvas.drawCircle(
    r.topLeft + Offset(r.width * 0.72, r.height * 0.22),
    r.shortestSide * 0.09,
    Paint()..color = const Color(0xFFFFF3C4),
  );
}

class _FramePainter extends CustomPainter {
  _FramePainter(this.picture, this.day);
  final Size picture;
  final DateTime day;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
    final s = math.min(
      size.width / picture.width,
      size.height / picture.height,
    );
    final w = picture.width * s, h = picture.height * s;
    final rect = Rect.fromLTWH(
      (size.width - w) / 2,
      (size.height - h) / 2,
      w,
      h,
    );
    _paintScene(canvas, rect);
    canvas.save();
    canvas.translate(rect.left, rect.top);
    MovieDateLabelPainter(day: day).paint(canvas, rect.size);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_) => false;
}

Future<void> writeMovieMockups(String dir) async {
  await loadMovieFont();
  Future<void> put(String name, CustomPainter p, Size size) async =>
      File('$dir/$name.png').writeAsBytes(await renderToPng(p, size));
  final day = DateTime(2026, 12, 12);
  const portrait = Size(1080, 1920), landscape = Size(1920, 1080);
  await put('date_portrait', _FramePainter(portrait, day), portrait);
  await put('date_landscape', _FramePainter(landscape, day), landscape);
  await put('date_letterboxed', _FramePainter(landscape, day), portrait);
  for (final b in Brightness.values) {
    for (final t in const [0.0, 0.25, 0.5, 1.0]) {
      await put(
        'outro_${b.name}_t${(t * 100).round()}',
        MovieOutroPainter(
          rangeText: 'December 2026',
          seconds: 31,
          brightness: b,
          t: t,
        ),
        portrait,
      );
    }
    await put(
      'outro_${b.name}_landscape',
      MovieOutroPainter(
        rangeText: 'December 2026',
        seconds: 31,
        brightness: b,
        t: 1,
      ),
      landscape,
    );
  }
}
