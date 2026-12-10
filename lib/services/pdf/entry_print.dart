import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/services/pdf/delta_to_pdf.dart';
import 'package:chirp_journal/services/pdf/pdf_options.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:intl/intl.dart';

/// Everything one entry prints, already filtered by the writer's options.
class EntryPrint {
  EntryPrint({
    required this.time,
    required this.kindLabel,
    required this.metaLine,
    required this.moodScore,
    required this.moodLine,
    required this.promptText,
    required this.photoNames,
    required this.otherMediaLine,
    required this.body,
  });

  final String time;

  /// 'Rant' or 'Tea'; null for a normal entry.
  final String? kindLabel;

  /// Place, labels and people the options allow, joined with ' · '.
  final String? metaLine;

  /// Score for Nib's face, when the mood is shown.
  final int? moodScore;

  /// 'Good · grateful, calm', or just the feelings.
  final String? moodLine;
  final String? promptText;
  final List<String> photoNames;

  /// '2 videos · 1 voice note': media a PDF can't hold.
  final String? otherMediaLine;
  final List<PdfBlock> body;
}

String _plural(int n, String one, String many) => '$n ${n == 1 ? one : many}';

EntryPrint entryPrint(
  JournalModel e,
  PdfOptions o, {
  String Function(DateTime)? formatTime,
}) {
  final at = e.timestamp ?? DateTime.now();

  final meta = [
    if (o.place && (e.address?.trim().isNotEmpty ?? false)) e.address!.trim(),
    if (o.labels) ...?e.labels,
    if (o.people) ...e.people,
  ];

  final score = o.mood ? moodScore(e.mood) : null;
  final feelingIds = o.mood ? e.feelings : const <String>[];
  final moodParts = [
    if (score != null) score.word,
    if (feelingIds.isNotEmpty) feelingIds.join(', '),
  ];

  final videos = e.videos?.length ?? 0;
  final audio = e.audio?.length ?? 0;
  final other = [
    if (videos > 0) _plural(videos, 'video', 'videos'),
    if (audio > 0) _plural(audio, 'voice note', 'voice notes'),
  ];

  return EntryPrint(
    time: (formatTime ?? DateFormat.jm().format)(at),
    kindLabel: switch (e.kind) {
      'rant' => 'Rant',
      'tea' => 'Tea',
      _ => null,
    },
    metaLine: meta.isEmpty ? null : meta.join(' · '),
    moodScore: score?.value,
    moodLine: moodParts.isEmpty ? null : moodParts.join(' · '),
    promptText: promptById(e.promptId)?.text,
    photoNames: o.photos ? List.of(e.images ?? const []) : const [],
    otherMediaLine: other.isEmpty ? null : other.join(' · '),
    body: parseDelta(e.json),
  );
}
