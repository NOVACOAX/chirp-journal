import 'dart:typed_data';

import 'package:chirp_journal/widgets/pdf/pdf_preview_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printing/printing.dart';

Future<PdfPreview> _show(WidgetTester tester, int pageCount) async {
  await tester.pumpWidget(
    MaterialApp(
      home: PdfPreviewScreen(
        bytes: Uint8List(0),
        fileName: 'x.pdf',
        pageCount: pageCount,
      ),
    ),
  );
  return tester.widget<PdfPreview>(find.byType(PdfPreview));
}

void main() {
  testWidgets('a long PDF previews only its first pages', (tester) async {
    final preview = await _show(tester, 120);
    expect(preview.pages, List.generate(maxPreviewPages, (i) => i));
    expect(
      find.text(
        'Showing the first $maxPreviewPages of 120 pages. '
        'Share and Print have them all.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a short PDF previews every page', (tester) async {
    final preview = await _show(tester, 3);
    expect(preview.pages, isNull);
    expect(find.textContaining('Showing the first'), findsNothing);
  });
}
