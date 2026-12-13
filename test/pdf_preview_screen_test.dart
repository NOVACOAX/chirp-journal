import 'dart:typed_data';

import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/widgets/pdf/pdf_preview_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:printing/printing.dart';

Future<PdfPreview> _show(
  WidgetTester tester,
  int pageCount, {
  String? vaultEntryId,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: PdfPreviewScreen(
        bytes: Uint8List(0),
        fileName: 'x.pdf',
        pageCount: pageCount,
        vaultEntryId: vaultEntryId,
      ),
    ),
  );
  return tester.widget<PdfPreview>(find.byType(PdfPreview));
}

void main() {
  tearDown(() => VaultService.instance = VaultService());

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

  testWidgets('a PDF of vault entries closes when the vault locks', (
    tester,
  ) async {
    final vault = VaultService();
    VaultService.instance = vault;
    await _show(tester, 3, vaultEntryId: 'v1');
    expect(vault.openEditors, {'v1'});
    await tester.pumpWidget(const SizedBox());
    expect(vault.openEditors, isEmpty);
  });

  testWidgets('Share and Print are the app\'s own, so leaving for them '
      'doesn\'t lock the vault', (tester) async {
    final preview = await _show(tester, 3);
    expect(preview.allowSharing, isFalse);
    expect(preview.allowPrinting, isFalse);
    expect(find.byTooltip('Share'), findsOneWidget);
    expect(find.byTooltip('Print'), findsOneWidget);
  });
}
