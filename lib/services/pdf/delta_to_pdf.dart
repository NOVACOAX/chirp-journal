import 'package:chirp_journal/services/quill_json.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// One run of text with the same inline formatting.
class PdfSpan {
  PdfSpan(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.strike = false,
    this.link,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool strike;
  final String? link;
}

/// A line of an entry, as the PDF lays it out.
sealed class PdfBlock {
  const PdfBlock();
}

class PdfParagraph extends PdfBlock {
  const PdfParagraph(this.spans);
  final List<PdfSpan> spans;
}

class PdfHeading extends PdfBlock {
  const PdfHeading(this.level, this.spans);
  final int level;
  final List<PdfSpan> spans;
}

class PdfListItem extends PdfBlock {
  const PdfListItem(
    this.spans, {
    required this.ordered,
    required this.indent,
    required this.number,
  });
  final List<PdfSpan> spans;
  final bool ordered;
  final int indent;
  final int number;
}

class PdfCheckItem extends PdfBlock {
  const PdfCheckItem(this.spans, {required this.checked, required this.indent});
  final List<PdfSpan> spans;
  final bool checked;
  final int indent;
}

class PdfQuote extends PdfBlock {
  const PdfQuote(this.spans);
  final List<PdfSpan> spans;
}

class PdfCode extends PdfBlock {
  const PdfCode(this.text);
  final String text;
}

/// Turns a stored Quill delta (`JournalModel.json`) into PDF blocks.
///
/// Quill puts block formatting (headings, lists, quotes, code) on the
/// newline that ends a line, so spans are buffered until a `\n` arrives.
/// Embeds and unknown attributes are dropped; this never throws.
List<PdfBlock> parseDelta(String? deltaJson) {
  final List<dynamic> ops;
  try {
    ops = quillOpsFromJsonString(deltaJson);
  } catch (_) {
    return [];
  }

  final blocks = <PdfBlock>[];
  var spans = <PdfSpan>[];
  // * Ordered-list counters per indent level; reset by any non-list line.
  final counters = <int, int>{};
  final code = <String>[];

  void flushCode() {
    if (code.isEmpty) return;
    blocks.add(PdfCode(code.join('\n')));
    code.clear();
  }

  void endLine(Map attrs) {
    final lineSpans = spans;
    spans = <PdfSpan>[];
    final text = lineSpans.map((s) => s.text).join();

    if (attrs['code-block'] != null && attrs['code-block'] != false) {
      code.add(text);
      counters.clear();
      return;
    }
    flushCode();

    final list = attrs['list'];
    final indent = _int(attrs['indent']);
    if (list == 'ordered' || list == 'bullet') {
      counters.removeWhere((level, _) => level > indent);
      final number = list == 'ordered' ? (counters[indent] ?? 0) + 1 : 0;
      if (list == 'ordered') counters[indent] = number;
      blocks.add(
        PdfListItem(
          lineSpans,
          ordered: list == 'ordered',
          indent: indent,
          number: number,
        ),
      );
      return;
    }
    counters.clear();
    if (list == 'checked' || list == 'unchecked') {
      blocks.add(
        PdfCheckItem(lineSpans, checked: list == 'checked', indent: indent),
      );
      return;
    }
    final header = _int(attrs['header']);
    if (header >= 1 && header <= 3) {
      blocks.add(PdfHeading(header, lineSpans));
    } else if (attrs['blockquote'] == true) {
      blocks.add(PdfQuote(lineSpans));
    } else {
      blocks.add(PdfParagraph(lineSpans));
    }
  }

  for (final op in ops) {
    if (op is! Map) continue;
    final insert = op['insert'];
    if (insert is! String) continue;
    final attrs = op['attributes'] is Map ? op['attributes'] as Map : const {};
    final parts = insert.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].isNotEmpty) {
        spans.add(
          PdfSpan(
            parts[i],
            bold: attrs['bold'] == true,
            italic: attrs['italic'] == true,
            underline: attrs['underline'] == true,
            strike: attrs['strike'] == true,
            link: attrs['link'] is String ? attrs['link'] as String : null,
          ),
        );
      }
      if (i < parts.length - 1) endLine(attrs);
    }
  }
  if (spans.isNotEmpty) endLine(const {});
  flushCode();

  // * Quill always ends with a newline; blank lines at the edges are noise.
  bool blank(PdfBlock b) =>
      b is PdfParagraph && b.spans.every((s) => s.text.trim().isEmpty);
  while (blocks.isNotEmpty && blank(blocks.last)) {
    blocks.removeLast();
  }
  while (blocks.isNotEmpty && blank(blocks.first)) {
    blocks.removeAt(0);
  }
  return blocks;
}

int _int(Object? v) => v is int ? v : (v is num ? v.toInt() : 0);

/// Text styles the converter draws with.
class PdfTextStyles {
  PdfTextStyles({
    required this.body,
    required this.h1,
    required this.h2,
    required this.h3,
    required this.code,
    required this.accent,
  });

  /// Built-in fonts only; for tests and as a last resort.
  factory PdfTextStyles.plain({PdfColor accent = PdfColors.blueGrey700}) {
    const body = pw.TextStyle(fontSize: 11, lineSpacing: 2);
    return PdfTextStyles(
      body: body,
      h1: body.copyWith(fontSize: 18, fontWeight: pw.FontWeight.bold),
      h2: body.copyWith(fontSize: 15, fontWeight: pw.FontWeight.bold),
      h3: body.copyWith(fontSize: 13, fontWeight: pw.FontWeight.bold),
      code: body.copyWith(font: pw.Font.courier(), fontSize: 10),
      accent: accent,
    );
  }

  final pw.TextStyle body;
  final pw.TextStyle h1;
  final pw.TextStyle h2;
  final pw.TextStyle h3;
  final pw.TextStyle code;
  final PdfColor accent;
}

const double _indentStep = 14;

/// Lays out [blocks] as PDF widgets, one per line, so a `MultiPage` can
/// break between any two of them.
List<pw.Widget> renderBlocks(List<PdfBlock> blocks, PdfTextStyles styles) {
  final out = <pw.Widget>[];
  for (final block in blocks) {
    out.add(switch (block) {
      PdfParagraph(:final spans) => _para(spans, styles.body),
      PdfHeading(:final level, :final spans) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 6, bottom: 2),
        child: _rich(spans, switch (level) {
          1 => styles.h1,
          2 => styles.h2,
          _ => styles.h3,
        }),
      ),
      PdfListItem(:final spans, :final ordered, :final indent, :final number) =>
        _marked(
          pw.Text(ordered ? '$number.' : '•', style: styles.body),
          spans,
          indent,
          styles.body,
        ),
      PdfCheckItem(:final spans, :final checked, :final indent) => _marked(
        _checkBox(checked, styles),
        spans,
        indent,
        styles.body,
      ),
      PdfQuote(:final spans) => pw.Container(
        margin: const pw.EdgeInsets.symmetric(vertical: 2),
        padding: const pw.EdgeInsets.only(left: 8),
        decoration: pw.BoxDecoration(
          border: pw.Border(
            left: pw.BorderSide(color: styles.accent, width: 2),
          ),
        ),
        child: _rich(
          spans,
          styles.body.copyWith(fontStyle: pw.FontStyle.italic),
        ),
      ),
      PdfCode(:final text) => pw.Container(
        width: double.infinity,
        margin: const pw.EdgeInsets.symmetric(vertical: 3),
        padding: const pw.EdgeInsets.all(6),
        color: PdfColors.grey200,
        child: pw.Text(
          text,
          style: styles.code,
          overflow: pw.TextOverflow.span,
        ),
      ),
    });
  }
  return out;
}

pw.Widget _para(List<PdfSpan> spans, pw.TextStyle style) => pw.Padding(
  padding: const pw.EdgeInsets.only(bottom: 3),
  child: spans.isEmpty ? pw.SizedBox(height: 8) : _rich(spans, style),
);

pw.Widget _marked(
  pw.Widget mark,
  List<PdfSpan> spans,
  int indent,
  pw.TextStyle style,
) => pw.Padding(
  padding: pw.EdgeInsets.only(left: indent * _indentStep, bottom: 2),
  child: pw.Row(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.SizedBox(width: _indentStep + 4, child: mark),
      pw.Expanded(child: _rich(spans, style)),
    ],
  ),
);

pw.Widget _checkBox(bool checked, PdfTextStyles styles) => pw.Padding(
  padding: const pw.EdgeInsets.only(top: 2),
  child: pw.Container(
    width: 9,
    height: 9,
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: PdfColors.grey800, width: 0.8),
    ),
    child: checked
        ? pw.CustomPaint(
            size: const PdfPoint(9, 9),
            painter: (canvas, size) {
              canvas
                ..setStrokeColor(PdfColors.grey900)
                ..setLineWidth(1.2)
                ..moveTo(1.8, 4.6)
                ..lineTo(3.8, 2.2)
                ..lineTo(7.4, 7.2)
                ..strokePath();
            },
          )
        : null,
  ),
);

// * span: a paragraph longer than a page flows on to the next page
// * instead of failing the whole PDF.
pw.Widget _rich(List<PdfSpan> spans, pw.TextStyle base) => pw.RichText(
  overflow: pw.TextOverflow.span,
  text: pw.TextSpan(
    style: base,
    children: [
      for (final s in spans)
        if (s.link != null)
          pw.WidgetSpan(
            child: pw.UrlLink(
              destination: s.link!,
              child: pw.Text(
                s.text,
                style: _style(
                  s,
                  base,
                ).copyWith(decoration: pw.TextDecoration.underline),
              ),
            ),
          )
        else
          pw.TextSpan(text: s.text, style: _style(s, base)),
    ],
  ),
);

pw.TextStyle _style(PdfSpan s, pw.TextStyle base) {
  final decorations = <pw.TextDecoration>[
    if (s.underline) pw.TextDecoration.underline,
    if (s.strike) pw.TextDecoration.lineThrough,
  ];
  return base.copyWith(
    fontWeight: s.bold ? pw.FontWeight.bold : null,
    fontStyle: s.italic ? pw.FontStyle.italic : null,
    decoration: decorations.isEmpty
        ? null
        : pw.TextDecoration.combine(decorations),
  );
}
