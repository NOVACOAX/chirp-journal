import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/pdf/pdf_options.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

JournalModel _e(String id, DateTime t, {int privacy = 0}) => JournalModel(
  id: id,
  json: '[{"insert":"$id\\n"}]',
  timestamp: t,
  privacyLevel: privacy,
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    DraftEntries.reset();
  });
  tearDown(DraftEntries.reset);

  test('share defaults leave place, people and labels off', () {
    final o = PdfOptions.defaults(PdfJob.share);
    expect(o.photos, isTrue);
    expect(o.mood, isTrue);
    expect(o.place, isFalse);
    expect(o.people, isFalse);
    expect(o.labels, isFalse);
    expect(o.includeVault, isFalse);
  });

  test('export defaults turn everything on except private', () {
    final o = PdfOptions.defaults(PdfJob.export);
    expect([
      o.photos,
      o.mood,
      o.place,
      o.people,
      o.labels,
    ], everyElement(isTrue));
    expect(o.includeVault, isFalse);
  });

  test('fromJson fills missing keys from the job defaults', () {
    final o = PdfOptions.fromJson({'photos': false}, PdfJob.share);
    expect(o.photos, isFalse);
    expect(o.mood, isTrue);
    expect(o.place, isFalse);
    expect(PdfOptions.fromJson(null, PdfJob.export).place, isTrue);
    expect(PdfOptions.fromJson({'place': 'yes'}, PdfJob.share).place, isFalse);
  });

  test('choices are remembered per job', () async {
    final share = PdfOptions.defaults(PdfJob.share)..place = true;
    await savePdfOptions(PdfJob.share, share);
    expect((await loadPdfOptions(PdfJob.share)).place, isTrue);
    expect((await loadPdfOptions(PdfJob.export)).labels, isTrue);
    expect((await loadPdfOptions(PdfJob.export)).includeVault, isFalse);
  });

  test('"Include private entries" is never remembered', () async {
    // Ticked once for a personal copy, it must not carry into the next
    // export, which may be for a friend.
    final export = PdfOptions.defaults(PdfJob.export)..includeVault = true;
    await savePdfOptions(PdfJob.export, export);
    expect((await loadPdfOptions(PdfJob.export)).includeVault, isFalse);
  });

  test(
    'selectEntriesForExport keeps the range inclusive and sorts oldest first',
    () {
      final all = [
        _e('mar', DateTime(2026, 3, 1)),
        _e('feb-end', DateTime(2026, 2, 28, 23, 59)),
        _e('jan', DateTime(2026, 1, 31, 23, 59)),
        _e('feb-start', DateTime(2026, 2, 1)),
      ];
      final picked = selectEntriesForExport(
        all,
        from: DateTime(2026, 2, 1),
        to: DateTime(2026, 2, 28),
        includeVault: false,
      );
      expect(picked.map((e) => e.id), ['feb-start', 'feb-end']);
    },
  );

  test(
    'selectEntriesForExport drops deleted entries, drafts, stubs and waiting '
    'entries always, opened vault entries unless asked',
    () {
      final day = DateTime(2026, 2, 10);
      final draft = _e('draft', day);
      DraftEntries.start(draft);
      final all = [
        _e('live', day),
        _e('waiting', day, privacy: 1),
        _e('opened', day, privacy: 2),
        _e('stub', day, privacy: 2)..sealed = 'v1:abc',
        _e('gone', day)..markDeleted(day),
        draft,
      ];
      List<String?> ids(bool p) => selectEntriesForExport(
        all,
        from: day,
        to: day,
        includeVault: p,
      ).map((e) => e.id).toList();
      expect(ids(false), ['live']);
      expect(ids(true), unorderedEquals(['live', 'opened']));
    },
  );

  test('rangeFor this month, this year, all and custom', () {
    final now = DateTime(2026, 12, 10, 15);
    final month = rangeFor(ExportRange.thisMonth, now);
    expect(month.from, DateTime(2026, 12, 1));
    expect(month.to, DateTime(2026, 12, 31));
    final year = rangeFor(ExportRange.thisYear, now);
    expect(year.from, DateTime(2026, 1, 1));
    expect(year.to, DateTime(2026, 12, 31));
    final all = rangeFor(
      ExportRange.all,
      now,
      earliest: DateTime(2023, 5, 6, 8),
    );
    expect(all.from, DateTime(2023, 5, 6));
    expect(all.to, DateTime(2026, 12, 10));
    expect(rangeFor(ExportRange.all, now).from, DateTime(2026, 12, 10));
    final custom = rangeFor(
      ExportRange.custom,
      now,
      custom: DateTimeRange(
        start: DateTime(2026, 4, 2),
        end: DateTime(2026, 4, 9),
      ),
    );
    expect(custom.from, DateTime(2026, 4, 2));
    expect(custom.to, DateTime(2026, 4, 9));
  });

  test('export leaves out clips', () {
    final picked = selectEntriesForExport(
      [
        JournalModel(id: 'e', timestamp: DateTime(2026, 4, 2)),
        JournalModel(id: 'c', timestamp: DateTime(2026, 4, 2), kind: 'clip'),
      ],
      from: DateTime(2026, 4, 1),
      to: DateTime(2026, 4, 9),
      includeVault: true,
    );
    expect(picked.map((e) => e.id), ['e']);
  });
}
