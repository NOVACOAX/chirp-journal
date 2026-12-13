import 'dart:async';

import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/pdf/journal_pdf.dart';
import 'package:chirp_journal/services/pdf/pdf_options.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/pdf/pdf_preview_screen.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';

typedef PdfConfirm =
    Future<void> Function(PdfOptions options, List<JournalModel> entries);

/// Shows the Share as PDF sheet for [entry], then builds and previews it.
Future<void> sharePdfForEntry(JournalModel entry) =>
    _show(PdfOptionsSheet(job: PdfJob.share, entry: entry));

/// Shows the Export as PDF sheet, then builds and previews the range.
Future<void> showExportPdfSheet() =>
    _show(const PdfOptionsSheet(job: PdfJob.export));

Future<void> _show(Widget sheet) => showModalBottomSheet<void>(
  context: Get.overlayContext ?? Get.context!,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => SafeArea(child: sheet),
);

/// What goes into a PDF. One widget for both jobs: sharing one [entry],
/// or exporting a date range of the whole journal.
class PdfOptionsSheet extends StatefulWidget {
  const PdfOptionsSheet({
    super.key,
    required this.job,
    this.entry,
    this.onConfirm,
    this.now,
  });

  final PdfJob job;
  final JournalModel? entry;

  /// Runs after the choices are saved and the sheet closes. Defaults to
  /// building the PDF and opening the preview.
  final PdfConfirm? onConfirm;

  /// For tests: the day "This month" and "This year" count from.
  final DateTime? now;

  @override
  State<PdfOptionsSheet> createState() => _PdfOptionsSheetState();
}

class _PdfOptionsSheetState extends State<PdfOptionsSheet> {
  PdfOptions? _options;
  ExportRange _range = ExportRange.thisMonth;
  DateTimeRange? _custom;

  bool get _export => widget.job == PdfJob.export;
  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    loadPdfOptions(widget.job).then((o) {
      if (mounted) setState(() => _options = o);
    });
  }

  List<JournalModel> _entries(PdfOptions o) {
    if (!_export) return [if (widget.entry != null) widget.entry!];
    DateTime? earliest;
    for (final e in allJournalEntries) {
      final t = e.timestamp;
      if (t != null &&
          !e.isDeleted &&
          (earliest == null || t.isBefore(earliest))) {
        earliest = t;
      }
    }
    final r = rangeFor(_range, _now, custom: _custom, earliest: earliest);
    return selectEntriesForExport(
      allJournalEntries,
      from: r.from,
      to: r.to,
      includeVault: o.includeVault,
    );
  }

  Future<void> _pickRange(ExportRange? r) async {
    if (r == null) return;
    if (r == ExportRange.custom) {
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2000),
        lastDate: _now,
        initialDateRange: _custom,
      );
      if (picked == null) return;
      _custom = picked;
    }
    setState(() => _range = r);
  }

  String _rangeLabel(ExportRange r) => switch (r) {
    ExportRange.thisMonth => 'This month',
    ExportRange.thisYear => 'This year',
    ExportRange.all => 'All',
    ExportRange.custom =>
      _custom == null
          ? 'Choose dates…'
          : '${DateFormat.yMMMd().format(_custom!.start)} – '
                '${DateFormat.yMMMd().format(_custom!.end)}',
  };

  Future<void> _confirm(PdfOptions o, List<JournalModel> entries) async {
    await savePdfOptions(widget.job, o);
    if (!mounted) return;
    final navigator = Navigator.of(context);
    final confirm = widget.onConfirm ?? _buildAndPreview(widget.job, context);
    if (widget.onConfirm == null) navigator.pop();
    await confirm(o, entries);
  }

  @override
  Widget build(BuildContext context) {
    final o = _options;
    final theme = Theme.of(context);
    if (o == null) {
      return const SizedBox(height: 200);
    }
    final entries = _entries(o);
    final n = entries.length;

    Widget check(String label, bool value, void Function(bool) set) =>
        CheckboxListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(label),
          value: value,
          onChanged: (v) => setState(() => set(v ?? false)),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _export ? 'Export as PDF' : 'Share as PDF',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          if (_export) ...[
            Row(
              children: [
                Text('Range', style: theme.textTheme.bodyLarge),
                const SizedBox(width: 16),
                DropdownButton<ExportRange>(
                  value: _range,
                  onChanged: _pickRange,
                  items: [
                    for (final r in ExportRange.values)
                      DropdownMenuItem(value: r, child: Text(_rangeLabel(r))),
                  ],
                ),
              ],
            ),
            Text(
              n == 0
                  ? 'No entries in this range'
                  : '$n ${n == 1 ? 'entry' : 'entries'}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.outline,
              ),
            ),
            const SizedBox(height: 8),
          ],
          check('Photos', o.photos, (v) => o.photos = v),
          check('Mood and feelings', o.mood, (v) => o.mood = v),
          check('Place', o.place, (v) => o.place = v),
          check('People', o.people, (v) => o.people = v),
          check('Labels', o.labels, (v) => o.labels = v),
          // * Only while unlocked: locked vault entries can't be read.
          if (_export && VaultService.instance.isUnlocked)
            CheckboxListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: const Text('Include vault entries'),
              subtitle: const Text(
                'Anyone who opens this file can read these entries.',
              ),
              value: o.includeVault,
              onChanged: (v) => setState(() => o.includeVault = v ?? false),
            ),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: n == 0 ? null : () => _confirm(o, entries),
              child: Text(_export ? 'Create PDF' : 'Share'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Builds the PDF behind a progress dialog, then opens the preview.
PdfConfirm _buildAndPreview(PdfJob job, BuildContext context) {
  final seed = Theme.of(context).colorScheme.primary;
  // * The light scheme's primary is dark enough to read on paper and in
  // * greyscale, whatever theme the app is in.
  final accent = ColorScheme.fromSeed(seedColor: seed).primary;
  return (o, entries) async {
    final done = ValueNotifier(0);
    var cancelled = false;
    unawaited(
      Get.dialog(
        PopScope(
          canPop: false,
          child: AlertDialog(
            content: ValueListenableBuilder<int>(
              valueListenable: done,
              builder: (_, d, _) => Row(
                children: [
                  const SizedBox.square(
                    dimension: 24,
                    child: CircularProgressIndicator(strokeWidth: 3),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: Text(
                      entries.length > 1
                          ? 'Building PDF… $d of ${entries.length} entries'
                          : 'Building PDF…',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              if (job == PdfJob.export)
                TextButton(
                  onPressed: () => cancelled = true,
                  child: const Text('Cancel'),
                ),
            ],
          ),
        ),
        barrierDismissible: false,
      ),
    );
    try {
      final doc = await buildJournalDocument(
        entries,
        o,
        job: job,
        format: devicePageFormat(),
        accent: PdfColor.fromInt(accent.toARGB32()),
        onProgress: (d, _) => done.value = d,
        isCancelled: () => cancelled,
      );
      final bytes = await doc.save();
      final pageCount = doc.document.pdfPageList.pages.length;
      if (Get.isDialogOpen ?? false) Get.back();
      await Get.to(
        () => PdfPreviewScreen(
          bytes: bytes,
          fileName: pdfFileName(entries),
          pageCount: pageCount,
          vaultEntryId: vaultEntryIn(entries),
        ),
      );
    } on PdfCancelled {
      if (Get.isDialogOpen ?? false) Get.back();
    } catch (_) {
      if (Get.isDialogOpen ?? false) Get.back();
      Get.snackbar('PDF', 'Couldn\'t build the PDF. Please try again.');
    } finally {
      done.dispose();
    }
  };
}

/// `chirp-2026-12-10.pdf`, or `chirp-2026-01-01-to-2026-12-31.pdf`.
String pdfFileName(List<JournalModel> entries) {
  final f = DateFormat('yyyy-MM-dd');
  final first = entries.first.timestamp ?? DateTime.now();
  final last = entries.last.timestamp ?? first;
  final a = f.format(first), b = f.format(last);
  return a == b ? 'chirp-$a.pdf' : 'chirp-$a-to-$b.pdf';
}
