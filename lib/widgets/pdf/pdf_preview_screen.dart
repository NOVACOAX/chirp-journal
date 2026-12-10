import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

/// The preview draws each page it shows as an image in memory, so a long
/// export shows only this many. Share and Print still get the whole PDF.
const maxPreviewPages = 30;

/// A built PDF, with Share and Print.
class PdfPreviewScreen extends StatelessWidget {
  const PdfPreviewScreen({
    super.key,
    required this.bytes,
    required this.fileName,
    required this.pageCount,
  });

  final Uint8List bytes;
  final String fileName;
  final int pageCount;

  @override
  Widget build(BuildContext context) {
    final trimmed = pageCount > maxPreviewPages;
    return Scaffold(
      appBar: AppBar(title: const Text('PDF')),
      body: Column(
        children: [
          if (trimmed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                'Showing the first $maxPreviewPages of $pageCount pages. '
                'Share and Print have them all.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Expanded(
            child: PdfPreview(
              build: (_) async => bytes,
              pages: trimmed ? List.generate(maxPreviewPages, (i) => i) : null,
              pdfFileName: fileName,
              allowSharing: true,
              allowPrinting: true,
              canChangePageFormat: false,
              canChangeOrientation: false,
              canDebug: false,
            ),
          ),
        ],
      ),
    );
  }
}
