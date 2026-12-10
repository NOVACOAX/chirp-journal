import 'dart:convert';

import 'package:chirp_journal/services/pdf/delta_to_pdf.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

String _d(List<Map<String, dynamic>> ops) => jsonEncode(ops);

String _text(PdfBlock b) => switch (b) {
  PdfParagraph(:final spans) ||
  PdfHeading(:final spans) ||
  PdfListItem(:final spans) ||
  PdfCheckItem(:final spans) ||
  PdfQuote(:final spans) => spans.map((s) => s.text).join(),
  PdfCode(:final text) => text,
};

void main() {
  test('plain lines become paragraphs', () {
    final blocks = parseDelta(
      _d([
        {'insert': 'a\nb\n'},
      ]),
    );
    expect(blocks, hasLength(2));
    expect(blocks.every((b) => b is PdfParagraph), isTrue);
    expect(blocks.map(_text), ['a', 'b']);
  });

  test('inline attributes map to span flags', () {
    final blocks = parseDelta(
      _d([
        {
          'insert': 'B',
          'attributes': {'bold': true},
        },
        {
          'insert': 'I',
          'attributes': {'italic': true},
        },
        {
          'insert': 'U',
          'attributes': {'underline': true},
        },
        {
          'insert': 'S',
          'attributes': {'strike': true},
        },
        {
          'insert': 'L',
          'attributes': {'link': 'https://example.org'},
        },
        {'insert': '\n'},
      ]),
    );
    final spans = (blocks.single as PdfParagraph).spans;
    expect(spans.map((s) => s.text), ['B', 'I', 'U', 'S', 'L']);
    expect(spans[0].bold, isTrue);
    expect(spans[0].italic, isFalse);
    expect(spans[1].italic, isTrue);
    expect(spans[2].underline, isTrue);
    expect(spans[3].strike, isTrue);
    expect(spans[4].link, 'https://example.org');
  });

  test('header attribute on the newline makes a heading', () {
    final blocks = parseDelta(
      _d([
        {'insert': 'One'},
        {
          'insert': '\n',
          'attributes': {'header': 1},
        },
        {'insert': 'Two'},
        {
          'insert': '\n',
          'attributes': {'header': 2},
        },
        {'insert': 'Three'},
        {
          'insert': '\n',
          'attributes': {'header': 3},
        },
      ]),
    );
    expect(blocks.map((b) => (b as PdfHeading).level), [1, 2, 3]);
    expect(blocks.map(_text), ['One', 'Two', 'Three']);
  });

  test(
    'ordered list numbers restart after a non-list block and count per indent',
    () {
      Map<String, dynamic> item(String _, {int? indent}) => {
        'insert': '\n',
        'attributes': {'list': 'ordered', if (indent != null) 'indent': indent},
      };
      final blocks = parseDelta(
        _d([
          {'insert': 'a'},
          item('a'),
          {'insert': 'b'},
          item('b'),
          {'insert': 'b1'},
          item('b1', indent: 1),
          {'insert': 'c'},
          item('c'),
          {'insert': 'para\n'},
          {'insert': 'd'},
          item('d'),
          {'insert': 'e'},
          item('e'),
        ]),
      );
      final items = blocks.whereType<PdfListItem>().toList();
      expect(items.map((i) => i.number), [1, 2, 1, 3, 1, 2]);
      expect(items.map((i) => i.indent), [0, 0, 1, 0, 0, 0]);
      expect(items.every((i) => i.ordered), isTrue);
    },
  );

  test('bullet lists are not ordered', () {
    final blocks = parseDelta(
      _d([
        {'insert': 'x'},
        {
          'insert': '\n',
          'attributes': {'list': 'bullet'},
        },
      ]),
    );
    expect((blocks.single as PdfListItem).ordered, isFalse);
  });

  test('checklist checked and unchecked', () {
    final blocks = parseDelta(
      _d([
        {'insert': 'done'},
        {
          'insert': '\n',
          'attributes': {'list': 'checked'},
        },
        {'insert': 'todo'},
        {
          'insert': '\n',
          'attributes': {'list': 'unchecked'},
        },
      ]),
    );
    final items = blocks.cast<PdfCheckItem>();
    expect(items.map((i) => i.checked), [true, false]);
    expect(items.map(_text), ['done', 'todo']);
  });

  test('blockquote and code-block', () {
    final blocks = parseDelta(
      _d([
        {'insert': 'said'},
        {
          'insert': '\n',
          'attributes': {'blockquote': true},
        },
        {'insert': 'line 1'},
        {
          'insert': '\n',
          'attributes': {'code-block': true},
        },
        {'insert': 'line 2'},
        {
          'insert': '\n',
          'attributes': {'code-block': true},
        },
      ]),
    );
    expect(blocks, hasLength(2));
    expect(blocks[0], isA<PdfQuote>());
    expect((blocks[1] as PdfCode).text, 'line 1\nline 2');
  });

  test('unknown embeds and attributes fall back to text', () {
    final blocks = parseDelta(
      _d([
        {
          'insert': {'image': 'x.png'},
        },
        {
          'insert': 'red',
          'attributes': {'color': '#f00'},
        },
        {'insert': '\n'},
      ]),
    );
    expect(blocks.map(_text), ['red']);
  });

  test('null, empty and malformed JSON return no blocks', () {
    expect(parseDelta(null), isEmpty);
    expect(parseDelta(''), isEmpty);
    expect(parseDelta('{not json'), isEmpty);
  });

  test('blank lines inside the text are kept, trailing ones dropped', () {
    final blocks = parseDelta(
      _d([
        {'insert': 'a\n\nb\n\n\n'},
      ]),
    );
    expect(blocks.map(_text), ['a', '', 'b']);
  });

  test('renderBlocks builds a document for every block type', () async {
    final blocks = parseDelta(
      _d([
        {'insert': 'Head'},
        {
          'insert': '\n',
          'attributes': {'header': 1},
        },
        {
          'insert': 'bold',
          'attributes': {'bold': true},
        },
        {
          'insert': ' link',
          'attributes': {'link': 'https://example.org'},
        },
        {'insert': '\n'},
        {'insert': 'one'},
        {
          'insert': '\n',
          'attributes': {'list': 'ordered'},
        },
        {'insert': 'dot'},
        {
          'insert': '\n',
          'attributes': {'list': 'bullet', 'indent': 1},
        },
        {'insert': 'tick'},
        {
          'insert': '\n',
          'attributes': {'list': 'checked'},
        },
        {'insert': 'quote'},
        {
          'insert': '\n',
          'attributes': {'blockquote': true},
        },
        {'insert': 'code'},
        {
          'insert': '\n',
          'attributes': {'code-block': true},
        },
      ]),
    );
    final styles = PdfTextStyles.plain();
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(build: (_) => renderBlocks(blocks, styles)));
    final bytes = await doc.save();
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    expect(styles.accent, isA<PdfColor>());
  });
}
