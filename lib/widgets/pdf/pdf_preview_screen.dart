import 'dart:typed_data';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

/// The preview draws each page it shows as an image in memory, so a long
/// export shows only this many. Share and Print still get the whole PDF.
const maxPreviewPages = 30;

/// The first vault entry in [entries], so locking the vault can close a
/// preview that shows it.
String? vaultEntryIn(List<JournalModel> entries) =>
    entries.where((e) => e.inVault).firstOrNull?.id;

/// A built PDF, with Share and Print.
class PdfPreviewScreen extends StatefulWidget {
  const PdfPreviewScreen({
    super.key,
    required this.bytes,
    required this.fileName,
    required this.pageCount,
    this.vaultEntryId,
  });

  final Uint8List bytes;
  final String fileName;
  final int pageCount;

  /// A vault entry in the PDF, if any: locking the vault closes the
  /// preview.
  final String? vaultEntryId;

  @override
  State<PdfPreviewScreen> createState() => _PdfPreviewScreenState();
}

class _PdfPreviewScreenState extends State<PdfPreviewScreen> {
  VaultEditor? _vaultViewer;

  @override
  void initState() {
    super.initState();
    final id = widget.vaultEntryId;
    if (id != null) {
      _vaultViewer = VaultEditor(id, flush: () {}, close: _close);
      VaultService.instance.addEditor(_vaultViewer!);
    }
  }

  @override
  void dispose() {
    final viewer = _vaultViewer;
    if (viewer != null) VaultService.instance.removeEditor(viewer);
    super.dispose();
  }

  void _close() {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    if (route == null) return;
    if (!route.isCurrent) navigator.popUntil((r) => r == route);
    navigator.pop();
  }

  // * The package's own Share and Print would leave the app unannounced,
  // * and the vault would lock under them.
  Future<void> _share() => ExternalActivity.run(
    () => Printing.sharePdf(bytes: widget.bytes, filename: widget.fileName),
  );

  Future<void> _print() => ExternalActivity.run(
    () => Printing.layoutPdf(
      onLayout: (_) async => widget.bytes,
      name: widget.fileName,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final trimmed = widget.pageCount > maxPreviewPages;
    return Scaffold(
      appBar: AppBar(
        title: const Text('PDF'),
        actions: [
          IconButton(
            tooltip: 'Share',
            icon: const Icon(Icons.share),
            onPressed: _share,
          ),
          IconButton(
            tooltip: 'Print',
            icon: const Icon(Icons.print),
            onPressed: _print,
          ),
        ],
      ),
      body: Column(
        children: [
          if (trimmed)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                'Showing the first $maxPreviewPages of ${widget.pageCount} '
                'pages. Share and Print have them all.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Expanded(
            child: PdfPreview(
              build: (_) async => widget.bytes,
              pages: trimmed ? List.generate(maxPreviewPages, (i) => i) : null,
              pdfFileName: widget.fileName,
              allowSharing: false,
              allowPrinting: false,
              useActions: false,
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
