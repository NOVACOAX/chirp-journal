import 'dart:io';
import 'dart:typed_data';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/pdf/delta_to_pdf.dart';
import 'package:chirp_journal/services/pdf/entry_print.dart';
import 'package:chirp_journal/services/pdf/pdf_images.dart';
import 'package:chirp_journal/services/pdf/pdf_options.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter/widgets.dart' show Locale, WidgetsBinding;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Thrown when the writer cancels a PDF that is still being built.
class PdfCancelled implements Exception {
  const PdfCancelled();
}

/// Letter in the US and Canada, A4 everywhere else.
PdfPageFormat pageFormatFor(Locale l) =>
    const {'US', 'CA'}.contains(l.countryCode)
    ? PdfPageFormat.letter
    : PdfPageFormat.a4;

/// The paper for the phone's own region. The app's locale won't do: it
/// sets no supportedLocales, so Flutter resolves every phone to en_US.
PdfPageFormat devicePageFormat() =>
    pageFormatFor(WidgetsBinding.instance.platformDispatcher.locale);

const _fontDir = '.assets/fonts/pdf';

Future<pw.Font> _font(String file) async =>
    pw.Font.ttf(await rootBundle.load('$_fontDir/$file'));

class _Fonts {
  _Fonts(this.regular, this.bold, this.italic, this.boldItalic, this.emoji);
  final pw.Font regular, bold, italic, boldItalic, emoji;

  static _Fonts? _cached;
  static Future<_Fonts> load() async => _cached ??= _Fonts(
    await _font('Inter-Regular.ttf'),
    await _font('Inter-Bold.ttf'),
    await _font('Inter-Italic.ttf'),
    await _font('Inter-BoldItalic.ttf'),
    await _font('NotoEmoji-Regular.ttf'),
  );
}

const _ink = PdfColor.fromInt(0xFF1B1B1B);
const _quiet = PdfColor.fromInt(0xFF5F5F5F);

/// Builds the PDF for [entries] (already chosen and in order).
///
/// [job] decides the cover: exports get one, a shared entry doesn't.
/// [onProgress] is called after each entry; when [isCancelled] turns true
/// the build stops with [PdfCancelled].
Future<pw.Document> buildJournalDocument(
  List<JournalModel> entries,
  PdfOptions o, {
  required PdfJob job,
  void Function(int done, int total)? onProgress,
  bool Function()? isCancelled,
  PdfPageFormat? format,
  PdfColor? accent,
}) async {
  final fonts = await _Fonts.load();
  final colour = accent ?? PdfColors.blueGrey800;
  const body = pw.TextStyle(fontSize: 11, color: _ink, lineSpacing: 2);
  final theme = pw.ThemeData.withFont(
    base: fonts.regular,
    bold: fonts.bold,
    italic: fonts.italic,
    boldItalic: fonts.boldItalic,
    fontFallback: [fonts.emoji],
  ).copyWith(defaultTextStyle: body);
  final styles = PdfTextStyles(
    body: body,
    h1: body.copyWith(fontSize: 18, fontWeight: pw.FontWeight.bold),
    h2: body.copyWith(fontSize: 15, fontWeight: pw.FontWeight.bold),
    h3: body.copyWith(fontSize: 13, fontWeight: pw.FontWeight.bold),
    code: body.copyWith(
      font: pw.Font.courier(),
      fontSize: 10,
      fontFallback: [fonts.regular, fonts.emoji],
    ),
    accent: colour,
  );

  final pageFormat = (format ?? PdfPageFormat.a4).applyMargin(
    left: 2 * PdfPageFormat.cm,
    top: 2 * PdfPageFormat.cm,
    right: 2 * PdfPageFormat.cm,
    bottom: 2 * PdfPageFormat.cm,
  );
  final doc = pw.Document(
    title: job == PdfJob.share ? 'Journal entry' : 'Chirp Journal',
    creator: 'Chirp Journal',
  );

  if (job == PdfJob.export && entries.isNotEmpty) {
    doc.addPage(_cover(entries, pageFormat, theme, colour));
  }

  final children = <pw.Widget>[];
  DateTime? day;
  for (var i = 0; i < entries.length; i++) {
    if (isCancelled?.call() ?? false) throw const PdfCancelled();
    final e = entries[i];
    final t = e.timestamp ?? DateTime.now();
    final p = entryPrint(e, o);
    final thisDay = DateTime(t.year, t.month, t.day);
    final newDay = day != thisDay;
    day = thisDay;
    children.addAll(
      await _entry(p, newDay ? thisDay : null, styles, colour, pageFormat),
    );
    onProgress?.call(i + 1, entries.length);
  }
  if (isCancelled?.call() ?? false) throw const PdfCancelled();

  doc.addPage(
    pw.MultiPage(
      pageTheme: pw.PageTheme(pageFormat: pageFormat, theme: theme),
      footer: (context) => pw.Container(
        alignment: pw.Alignment.centerRight,
        margin: const pw.EdgeInsets.only(top: 12),
        child: pw.Text(
          '${context.pageNumber} of ${context.pagesCount}',
          style: const pw.TextStyle(fontSize: 9, color: _quiet),
        ),
      ),
      build: (_) => children,
    ),
  );
  return doc;
}

/// [buildJournalDocument], saved to bytes.
Future<Uint8List> buildJournalPdf(
  List<JournalModel> entries,
  PdfOptions o, {
  required PdfJob job,
  void Function(int done, int total)? onProgress,
  bool Function()? isCancelled,
  PdfPageFormat? format,
  PdfColor? accent,
}) async {
  final doc = await buildJournalDocument(
    entries,
    o,
    job: job,
    onProgress: onProgress,
    isCancelled: isCancelled,
    format: format,
    accent: accent,
  );
  return doc.save();
}

pw.Page _cover(
  List<JournalModel> entries,
  PdfPageFormat format,
  pw.ThemeData theme,
  PdfColor accent,
) {
  final first = entries.first.timestamp!, last = entries.last.timestamp!;
  final f = DateFormat('d MMMM y');
  final range = _sameDay(first, last)
      ? f.format(first)
      : '${f.format(first)} – ${f.format(last)}';
  final n = entries.length;
  return pw.Page(
    pageTheme: pw.PageTheme(pageFormat: format, theme: theme),
    build: (_) => pw.Center(
      child: pw.Column(
        mainAxisSize: pw.MainAxisSize.min,
        children: [
          pw.Text(
            'Chirp Journal',
            style: pw.TextStyle(
              fontSize: 32,
              fontWeight: pw.FontWeight.bold,
              color: accent,
            ),
          ),
          pw.SizedBox(height: 16),
          pw.Text(range, style: const pw.TextStyle(fontSize: 14)),
          pw.SizedBox(height: 6),
          pw.Text(
            '$n ${n == 1 ? 'entry' : 'entries'}',
            style: const pw.TextStyle(fontSize: 12, color: _quiet),
          ),
        ],
      ),
    ),
  );
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

Future<List<pw.Widget>> _entry(
  EntryPrint p,
  DateTime? newDay,
  PdfTextStyles styles,
  PdfColor accent,
  PdfPageFormat format,
) async {
  const small = pw.TextStyle(fontSize: 9.5, color: _quiet);

  // * Day heading, time and meta stay together: a Container never splits
  // * across pages, so a heading can't end up alone at a page's foot.
  final face = p.moodScore == null ? null : await nibFacePng(p.moodScore!);
  final head = pw.Container(
    margin: pw.EdgeInsets.only(top: newDay != null ? 4 : 14, bottom: 4),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        if (newDay != null)
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 14, bottom: 8),
            padding: const pw.EdgeInsets.only(bottom: 4),
            decoration: pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: accent, width: 1)),
            ),
            width: double.infinity,
            child: pw.Text(
              DateFormat('EEEE, d MMMM y').format(newDay),
              style: pw.TextStyle(
                fontSize: 16,
                fontWeight: pw.FontWeight.bold,
                color: accent,
              ),
            ),
          ),
        pw.Row(
          children: [
            pw.Text(
              p.time,
              style: pw.TextStyle(
                fontWeight: pw.FontWeight.bold,
                fontSize: 10.5,
              ),
            ),
            if (p.kindLabel != null)
              pw.Container(
                margin: const pw.EdgeInsets.only(left: 6),
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 4,
                  vertical: 1,
                ),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: _quiet, width: 0.6),
                  borderRadius: pw.BorderRadius.circular(3),
                ),
                child: pw.Text(p.kindLabel!, style: small),
              ),
          ],
        ),
        if (p.metaLine != null)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 2),
            child: pw.Text(p.metaLine!, style: small),
          ),
        if (p.moodLine != null)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 4),
            child: pw.Row(
              children: [
                if (face != null)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(right: 6),
                    child: pw.Image(
                      pw.MemoryImage(face),
                      width: 18,
                      height: 18,
                    ),
                  ),
                pw.Text(p.moodLine!, style: small),
              ],
            ),
          ),
        if (p.promptText != null)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 6),
            child: pw.Text(
              p.promptText!,
              style: styles.body.copyWith(
                fontStyle: pw.FontStyle.italic,
                color: _quiet,
              ),
            ),
          ),
      ],
    ),
  );

  final out = <pw.Widget>[head, ...renderBlocks(p.body, styles)];

  final photos = <Uint8List>[];
  // * Two to a row print at under half the page width: 1000 px is plenty,
  // * and keeps a big export's memory down.
  final longEdge = p.photoNames.length == 1 ? 1600 : 1000;
  for (final name in p.photoNames) {
    final bytes = await _photo(name, longEdge);
    if (bytes != null) photos.add(bytes);
  }
  if (photos.isNotEmpty) {
    final maxHeight = format.availableHeight * 0.55;
    const gap = 6.0;
    if (photos.length == 1) {
      out.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 6),
          child: pw.Image(
            pw.MemoryImage(photos.single),
            height: maxHeight,
            fit: pw.BoxFit.contain,
            alignment: pw.Alignment.centerLeft,
          ),
        ),
      );
    } else {
      final cell = (format.availableWidth - gap) / 2;
      for (var i = 0; i < photos.length; i += 2) {
        out.add(
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: gap),
            child: pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                for (final bytes in photos.skip(i).take(2)) ...[
                  pw.SizedBox(
                    width: cell,
                    height: cell * 0.75,
                    child: pw.Image(
                      pw.MemoryImage(bytes),
                      fit: pw.BoxFit.cover,
                    ),
                  ),
                  pw.SizedBox(width: gap),
                ],
              ],
            ),
          ),
        );
      }
    }
  }
  if (p.otherMediaLine != null) {
    out.add(
      pw.Padding(
        padding: const pw.EdgeInsets.only(top: 4),
        child: pw.Text(p.otherMediaLine!, style: small),
      ),
    );
  }
  return out;
}

Future<Uint8List?> _photo(String name, int longEdge) async {
  final dir = appData.value.directory;
  if (dir == null || name.isEmpty) return null;
  return printablePhoto(File('$dir/media/images/$name'), longEdge: longEdge);
}
