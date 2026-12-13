import 'dart:convert';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:shared_preferences/shared_preferences.dart';

/// Sharing one entry with a friend, or exporting a range to print.
enum PdfJob { share, export }

/// What goes into a PDF. Sharing leaves place, people and labels out by
/// default, so a friend sees only what the writer chose to show.
class PdfOptions {
  PdfOptions({
    required this.photos,
    required this.mood,
    required this.place,
    required this.people,
    required this.labels,
    required this.includeVault,
  });

  factory PdfOptions.defaults(PdfJob job) {
    final export = job == PdfJob.export;
    return PdfOptions(
      photos: true,
      mood: true,
      place: export,
      people: export,
      labels: export,
      includeVault: false,
    );
  }

  factory PdfOptions.fromJson(Map? json, PdfJob job) {
    final d = PdfOptions.defaults(job);
    bool read(String key, bool fallback) =>
        json?[key] is bool ? json![key] as bool : fallback;
    return PdfOptions(
      photos: read('photos', d.photos),
      mood: read('mood', d.mood),
      place: read('place', d.place),
      people: read('people', d.people),
      labels: read('labels', d.labels),
      // * Never remembered: vault entries are opted into each time.
      includeVault: d.includeVault,
    );
  }

  bool photos;
  bool mood;
  bool place;
  bool people;
  bool labels;
  bool includeVault;

  Map<String, bool> toJson() => {
    'photos': photos,
    'mood': mood,
    'place': place,
    'people': people,
    'labels': labels,
  };
}

String _key(PdfJob job) =>
    job == PdfJob.share ? 'pdfShareOptions' : 'pdfExportOptions';

/// The writer's last choices for [job], on this phone only (never synced).
Future<PdfOptions> loadPdfOptions(PdfJob job) async {
  final prefs = await SharedPreferences.getInstance();
  final raw = prefs.getString(_key(job));
  Map? json;
  if (raw != null) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) json = decoded;
    } catch (_) {}
  }
  return PdfOptions.fromJson(json, job);
}

Future<void> savePdfOptions(PdfJob job, PdfOptions options) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_key(job), jsonEncode(options.toJson()));
}

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// Kept entries written on the days [from] to [to] (both included, local
/// time), oldest first. Drafts, deleted entries, vault stubs and entries
/// waiting for the vault never go in; opened vault entries only when
/// [includeVault] is set.
List<JournalModel> selectEntriesForExport(
  Iterable<JournalModel> all, {
  required DateTime from,
  required DateTime to,
  required bool includeVault,
}) {
  final start = _day(from);
  final end = _day(to).add(const Duration(days: 1));
  final picked = all.where((e) {
    final t = e.timestamp;
    if (t == null || e.isDeleted || e.isClip) return false;
    if (e.id != null && DraftEntries.isDraft(e.id!)) return false;
    if (e.hiddenByVault) return false;
    if (e.privacyLevel != 0 && !includeVault) return false;
    return !t.isBefore(start) && t.isBefore(end);
  }).toList()..sort((a, b) => a.timestamp!.compareTo(b.timestamp!));
  return picked;
}

enum ExportRange { thisMonth, thisYear, all, custom }

/// The first and last day [r] covers. `all` runs from the [earliest]
/// entry's day (today when there are none) to today.
({DateTime from, DateTime to}) rangeFor(
  ExportRange r,
  DateTime now, {
  DateTimeRange? custom,
  DateTime? earliest,
}) {
  final today = _day(now);
  return switch (r) {
    ExportRange.thisMonth => (
      from: DateTime(now.year, now.month, 1),
      to: DateTime(now.year, now.month + 1, 0),
    ),
    ExportRange.thisYear => (
      from: DateTime(now.year, 1, 1),
      to: DateTime(now.year, 12, 31),
    ),
    ExportRange.all => (from: _day(earliest ?? now), to: today),
    ExportRange.custom => (
      from: _day(custom?.start ?? now),
      to: _day(custom?.end ?? now),
    ),
  };
}
