import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/services/pdf/delta_to_pdf.dart';
import 'package:chirp_journal/services/pdf/entry_print.dart';
import 'package:chirp_journal/services/pdf/pdf_options.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:flutter_test/flutter_test.dart';

JournalModel _entry({
  String? address,
  List<String> labels = const [],
  List<String> people = const [],
  int? mood,
  List<String> feelings = const [],
  String? kind,
  List<String> images = const [],
  List<String> videos = const [],
  List<String> audio = const [],
  String? promptId,
}) => JournalModel(
  id: 'e1',
  json: '[{"insert":"Hello\\n"}]',
  timestamp: DateTime(2026, 12, 9, 18, 5),
  address: address,
  labels: labels,
  people: people,
  mood: mood,
  feelings: feelings,
  kind: kind,
  images: images,
  videos: videos,
  audio: audio,
  promptId: promptId,
);

PdfOptions _all() => PdfOptions.defaults(PdfJob.export);

void main() {
  test('metaLine joins place, labels and people only when allowed', () {
    final e = _entry(
      address: 'Westlands, Nairobi',
      labels: ['work'],
      people: ['Amy'],
    );
    expect(entryPrint(e, PdfOptions.defaults(PdfJob.share)).metaLine, isNull);
    expect(entryPrint(e, _all()).metaLine, 'Westlands, Nairobi · work · Amy');
    final noPlace = _all()..place = false;
    expect(entryPrint(e, noPlace).metaLine, 'work · Amy');
  });

  test('moodLine is score name plus feelings, hidden when mood is off', () {
    final e = _entry(mood: 4, feelings: ['grateful', 'calm']);
    final p = entryPrint(e, _all());
    expect(p.moodLine, '${moodScore(4)!.word} · grateful, calm');
    expect(p.moodScore, 4);
    final off = entryPrint(e, _all()..mood = false);
    expect(off.moodLine, isNull);
    expect(off.moodScore, isNull);
    expect(entryPrint(_entry(feelings: ['calm']), _all()).moodLine, 'calm');
    expect(entryPrint(_entry(), _all()).moodLine, isNull);
  });

  test('kindLabel for rant and tea, null for normal entries', () {
    expect(entryPrint(_entry(kind: 'rant'), _all()).kindLabel, 'Rant');
    expect(entryPrint(_entry(kind: 'tea'), _all()).kindLabel, 'Tea');
    expect(entryPrint(_entry(), _all()).kindLabel, isNull);
  });

  test('photos empty when photos option is off', () {
    final e = _entry(images: ['a.jpg', 'b.jpg']);
    expect(entryPrint(e, _all()).photoNames, ['a.jpg', 'b.jpg']);
    expect(entryPrint(e, _all()..photos = false).photoNames, isEmpty);
  });

  test('otherMediaLine counts videos and voice notes with plurals', () {
    expect(
      entryPrint(
        _entry(videos: ['v1', 'v2'], audio: ['a1']),
        _all(),
      ).otherMediaLine,
      '2 videos · 1 voice note',
    );
    expect(
      entryPrint(
        _entry(videos: ['v1'], audio: ['a1', 'a2']),
        _all(),
      ).otherMediaLine,
      '1 video · 2 voice notes',
    );
    expect(entryPrint(_entry(), _all()).otherMediaLine, isNull);
  });

  test('promptText comes from promptById', () {
    final prompt = prompts.first;
    expect(
      entryPrint(_entry(promptId: prompt.id), _all()).promptText,
      prompt.text,
    );
    expect(entryPrint(_entry(promptId: 'nope'), _all()).promptText, isNull);
  });

  test('time and body', () {
    final p = entryPrint(_entry(), _all(), formatTime: (t) => '${t.hour}h');
    expect(p.time, '18h');
    expect((p.body.single as PdfParagraph).spans.single.text, 'Hello');
  });
}
