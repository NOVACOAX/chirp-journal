import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/pdf/journal_pdf.dart';
import 'package:chirp_journal/services/pdf/pdf_images.dart';
import 'package:chirp_journal/services/pdf/pdf_options.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';

JournalModel _e(String id, DateTime t, String text, {List<String>? images}) =>
    JournalModel(
      id: id,
      json: '[{"insert":"$text\\n"}]',
      timestamp: t,
      images: images ?? const [],
    );

Uint8List _jpeg(int w, int h) => img.encodeJpg(
  img.Image(width: w, height: h)..clear(img.ColorRgb8(90, 140, 200)),
);

/// Runs [body] and returns every line printed or debugPrinted meanwhile.
Future<List<String>> _capture(Future<void> Function() body) async {
  final lines = <String>[];
  final oldDebugPrint = debugPrint;
  debugPrint = (String? m, {int? wrapWidth}) => lines.add(m ?? '');
  try {
    await runZoned(
      body,
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => lines.add(line),
      ),
    );
  } finally {
    debugPrint = oldDebugPrint;
  }
  return lines;
}

void main() {
  late Directory dir;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('journal_pdf_test');
    Directory('${dir.path}/media/images').createSync(recursive: true);
    appData.value = AppData()..directory = dir.path;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  testWidgets('single share entry builds without a cover', (tester) async {
    await tester.runAsync(() async {
      final doc = await buildJournalDocument(
        [_e('a', DateTime(2026, 12, 9, 9), 'Short')],
        PdfOptions.defaults(PdfJob.share),
        job: PdfJob.share,
      );
      final bytes = await doc.save();
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      expect(doc.document.pdfPageList.pages, hasLength(1));
    });
  });

  testWidgets(
    'a paragraph, quote or code block longer than a page spans pages',
    (tester) async {
      final long = List.filled(1500, 'word').join(' ');
      final json =
          '[{"insert":"$long\\n$long"},'
          '{"insert":"\\n","attributes":{"blockquote":true}},'
          '{"insert":"$long"},'
          '{"insert":"\\n","attributes":{"code-block":true}}]';
      await tester.runAsync(() async {
        final doc = await buildJournalDocument(
          [JournalModel(id: 'a', json: json, timestamp: DateTime(2026, 12, 9))],
          PdfOptions.defaults(PdfJob.share),
          job: PdfJob.share,
        );
        await doc.save();
        expect(doc.document.pdfPageList.pages.length, greaterThan(3));
      });
    },
  );

  testWidgets('export adds a cover page', (tester) async {
    await tester.runAsync(() async {
      final doc = await buildJournalDocument(
        [
          _e('a', DateTime(2026, 12, 8, 9), 'One'),
          _e('b', DateTime(2026, 12, 9, 9), 'Two'),
        ],
        PdfOptions.defaults(PdfJob.export),
        job: PdfJob.export,
      );
      await doc.save();
      expect(doc.document.pdfPageList.pages, hasLength(2));
    });
  });

  testWidgets('photos print and missing photo files are skipped', (
    tester,
  ) async {
    await tester.runAsync(() async {
      File(
        '${dir.path}/media/images/MA_IMG_ok.jpg',
      ).writeAsBytesSync(_jpeg(64, 48));
      final bytes = await buildJournalPdf(
        [
          _e(
            'a',
            DateTime(2026, 12, 9, 9),
            'With photos',
            images: ['MA_IMG_ok.jpg', 'MA_IMG_missing.jpg'],
          ),
        ],
        PdfOptions.defaults(PdfJob.export),
        job: PdfJob.export,
      );
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    });
  });

  testWidgets('photos are stored at the size they print', (tester) async {
    await tester.runAsync(() async {
      for (final n in ['p1', 'p2', 'p3']) {
        File(
          '${dir.path}/media/images/$n.jpg',
        ).writeAsBytesSync(_jpeg(2400, 1800));
      }
      final doc = await buildJournalDocument(
        [
          _e(
            'a',
            DateTime(2026, 12, 8, 9),
            'Pair',
            images: ['p1.jpg', 'p2.jpg'],
          ),
          _e('b', DateTime(2026, 12, 9, 9), 'One', images: ['p3.jpg']),
        ],
        PdfOptions.defaults(PdfJob.export),
        job: PdfJob.export,
      );
      await doc.save();
      final widths =
          doc.document.objects
              .whereType<PdfImage>()
              .map((i) => i.width)
              .toList()
            ..sort();
      // Nib faces are not in this export (no moods), so these are the photos.
      expect(widths, [1000, 1000, 1600]);
    });
  });

  testWidgets('accented and emoji text builds with glyphs', (tester) async {
    await tester.runAsync(() async {
      final lines = await _capture(() async {
        await buildJournalPdf(
          [_e('a', DateTime(2026, 12, 9, 9), 'Café 😊 naïve')],
          PdfOptions.defaults(PdfJob.share),
          job: PdfJob.share,
        );
      });
      expect(lines.where((l) => l.contains('Unable to find a font')), isEmpty);
    });
  });

  testWidgets('every mood prints a face', (tester) async {
    await tester.runAsync(() async {
      for (var score = 1; score <= 5; score++) {
        final png = await nibFacePng(score);
        expect(png, isNotNull);
        expect(png!.sublist(1, 4), [0x50, 0x4E, 0x47]); // 'PNG'
      }
      final entry = _e('a', DateTime(2026, 12, 9, 9), 'Mood')
        ..mood = 4
        ..feelings = ['calm'];
      final doc = await buildJournalDocument(
        [entry],
        PdfOptions.defaults(PdfJob.share),
        job: PdfJob.share,
      );
      await doc.save();
    });
  });

  testWidgets('cancel stops the build', (tester) async {
    await tester.runAsync(() async {
      var calls = 0;
      await expectLater(
        buildJournalPdf(
          [
            _e('a', DateTime(2026, 12, 8, 9), 'One'),
            _e('b', DateTime(2026, 12, 9, 9), 'Two'),
          ],
          PdfOptions.defaults(PdfJob.export),
          job: PdfJob.export,
          onProgress: (_, _) => calls++,
          isCancelled: () => calls > 0,
        ),
        throwsA(isA<PdfCancelled>()),
      );
    });
  });

  testWidgets('printablePhoto shrinks to the long edge', (tester) async {
    await tester.runAsync(() async {
      final f = File('${dir.path}/big.jpg')
        ..writeAsBytesSync(_jpeg(4000, 3000));
      final out = await printablePhoto(f);
      expect(out, isNotNull);
      final codec = await ui.instantiateImageCodec(out!);
      final frame = await codec.getNextFrame();
      expect(frame.image.width, 1600);
      expect(frame.image.height, 1200);
      expect(await printablePhoto(File('${dir.path}/nope.jpg')), isNull);
      final junk = File('${dir.path}/junk.jpg')
        ..writeAsStringSync('not a jpeg');
      expect(await printablePhoto(junk), isNull);
    });
  });

  test('pageFormatFor uses Letter in the US and Canada', () {
    expect(pageFormatFor(const Locale('en', 'US')), PdfPageFormat.letter);
    expect(pageFormatFor(const Locale('fr', 'CA')), PdfPageFormat.letter);
    expect(pageFormatFor(const Locale('en', 'KE')), PdfPageFormat.a4);
    expect(pageFormatFor(const Locale('en')), PdfPageFormat.a4);
  });

  testWidgets('devicePageFormat follows the phone, not the app locale', (
    tester,
  ) async {
    // The app sets no supportedLocales, so the app locale is always en_US.
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);
    tester.platformDispatcher.localeTestValue = const Locale('en', 'GB');
    expect(devicePageFormat(), PdfPageFormat.a4);
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    expect(devicePageFormat(), PdfPageFormat.letter);
  });
}
