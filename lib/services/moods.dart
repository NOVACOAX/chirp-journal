import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';

/// One step on the 1-5 mood scale, with the face and colours that go with it.
class MoodScore {
  const MoodScore({
    required this.value,
    required this.word,
    required this.face,
    required this.light,
    required this.dark,
  });

  /// 1 (awful) to 5 (great).
  final int value;
  final String word;
  final NibExpression face;

  /// Colour on light themes.
  final Color light;

  /// Colour on dark themes.
  final Color dark;

  Color color(Brightness b) => b == Brightness.dark ? dark : light;
}

/// Ordered 5 (great) down to 1 (awful).
const List<MoodScore> moodScores = [
  MoodScore(
    value: 5,
    word: 'Great',
    face: NibExpression.joyful,
    light: Color(0xFFD0500E),
    dark: Color(0xFFE8692A),
  ),
  MoodScore(
    value: 4,
    word: 'Good',
    face: NibExpression.happy,
    light: Color(0xFFEE9A5C),
    dark: Color(0xFFF7B98A),
  ),
  MoodScore(
    value: 3,
    word: 'Okay',
    face: NibExpression.curious,
    light: Color(0xFFE6E6E6),
    dark: Color(0xFF383838),
  ),
  MoodScore(
    value: 2,
    word: 'Bad',
    face: NibExpression.sleepy,
    light: Color(0xFF7FA9E8),
    dark: Color(0xFF9CC0F2),
  ),
  MoodScore(
    value: 1,
    word: 'Awful',
    face: NibExpression.sad,
    light: Color(0xFF3461C4),
    dark: Color(0xFF4F7FDC),
  ),
];

/// The score for [value], or null for none or anything outside 1-5.
MoodScore? moodScore(int? value) {
  for (final s in moodScores) {
    if (s.value == value) return s;
  }
  return null;
}

/// A named feeling; it takes the colour of the score it belongs to.
class Feeling {
  const Feeling(this.id, this.score);

  /// Stored on the entry, e.g. `calm`. Never rename one.
  final String id;

  /// The mood score whose colour this feeling uses.
  final int score;

  String get label => id[0].toUpperCase() + id.substring(1);
}

/// In the order they are shown.
const List<Feeling> feelings = [
  Feeling('happy', 5),
  Feeling('excited', 5),
  Feeling('proud', 5),
  Feeling('loved', 5),
  Feeling('grateful', 4),
  Feeling('calm', 4),
  Feeling('hopeful', 4),
  Feeling('nostalgic', 3),
  Feeling('tired', 3),
  Feeling('bored', 3),
  Feeling('sad', 2),
  Feeling('lonely', 2),
  Feeling('anxious', 2),
  Feeling('stressed', 2),
  Feeling('frustrated', 2),
  Feeling('angry', 1),
  Feeling('overwhelmed', 1),
];

Feeling? feelingById(String id) {
  for (final f in feelings) {
    if (f.id == id) return f;
  }
  return null;
}

/// The first feeling on [entry] this build knows. Ids from newer versions are
/// kept on the entry but skipped here.
Feeling? _firstKnownFeeling(JournalModel entry) {
  for (final id in entry.feelings) {
    final f = feelingById(id);
    if (f != null) return f;
  }
  return null;
}

/// The score's colour, else the first known feeling's colour, else null.
Color? moodColor(JournalModel entry, Brightness b) {
  final score = moodScore(entry.mood);
  if (score != null) return score.color(b);
  final feeling = _firstKnownFeeling(entry);
  return feeling == null ? null : moodScore(feeling.score)?.color(b);
}

/// The score's word, else the first known feeling's label, else null.
String? moodWord(JournalModel entry) {
  final score = moodScore(entry.mood);
  if (score != null) return score.word;
  return _firstKnownFeeling(entry)?.label;
}

const Color _darkOnMood = Color(0xFF1B1B1B);
const Color _lightOnMood = Color(0xFFFFFFFF);

/// Text colour for something filled with [fill]: dark or white, whichever has
/// the higher WCAG contrast.
Color onMoodColor(Color fill) {
  final fillLum = fill.computeLuminance();
  double contrast(Color other) {
    final l = other.computeLuminance();
    final hi = fillLum > l ? fillLum : l;
    final lo = fillLum > l ? l : fillLum;
    return (hi + 0.05) / (lo + 0.05);
  }

  return contrast(_darkOnMood) >= contrast(_lightOnMood)
      ? _darkOnMood
      : _lightOnMood;
}

/// A soft fill: [mood] at 30% over [surface]. Use this for backgrounds and
/// keep full-strength colour for small marks.
Color moodTint(Color mood, Color surface) =>
    Color.alphaBlend(mood.withValues(alpha: 0.30), surface);
