import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void expectClose(Color actual, Color expected) {
  int channel(double v) => (v * 255).round();
  expect(channel(actual.r), closeTo(channel(expected.r), 1));
  expect(channel(actual.g), closeTo(channel(expected.g), 1));
  expect(channel(actual.b), closeTo(channel(expected.b), 1));
}

void main() {
  test('every score 1-5 has a word, face and both colours', () {
    for (var n = 1; n <= 5; n++) {
      expect(moodScore(n), isNotNull, reason: 'score $n');
    }
    expect(moodScore(0), isNull);
    expect(moodScore(6), isNull);
    expect(moodScore(null), isNull);
    expect(moodScores.map((s) => s.value), [5, 4, 3, 2, 1]);
    expect(moodScores.map((s) => s.word), [
      'Great',
      'Good',
      'Okay',
      'Bad',
      'Awful',
    ]);
    expect(moodScores.map((s) => s.face), [
      NibExpression.joyful,
      NibExpression.happy,
      NibExpression.curious,
      NibExpression.sleepy,
      NibExpression.sad,
    ]);
  });

  test('colours match the spec', () {
    expect(moodScore(5)!.light, const Color(0xFFD0500E));
    expect(moodScore(4)!.light, const Color(0xFFEE9A5C));
    expect(moodScore(3)!.light, const Color(0xFFE6E6E6));
    expect(moodScore(2)!.light, const Color(0xFF7FA9E8));
    expect(moodScore(1)!.light, const Color(0xFF3461C4));
    expect(moodScore(5)!.dark, const Color(0xFFF7B98A));
    expect(moodScore(4)!.dark, const Color(0xFFE8692A));
    expect(moodScore(3)!.dark, const Color(0xFF383838));
    expect(moodScore(2)!.dark, const Color(0xFF4F7FDC));
    expect(moodScore(1)!.dark, const Color(0xFF9CC0F2));
    expect(moodScore(5)!.color(Brightness.light), const Color(0xFFD0500E));
    expect(moodScore(5)!.color(Brightness.dark), const Color(0xFFF7B98A));
  });

  test('feelings list is the 17 spec ids in order with their scores', () {
    expect(feelings.map((f) => f.id), [
      'happy',
      'excited',
      'proud',
      'loved',
      'grateful',
      'calm',
      'hopeful',
      'nostalgic',
      'tired',
      'bored',
      'sad',
      'lonely',
      'anxious',
      'stressed',
      'frustrated',
      'angry',
      'overwhelmed',
    ]);
    expect(feelings.map((f) => f.score), [
      5, 5, 5, 5, //
      4, 4, 4,
      3, 3, 3,
      2, 2, 2, 2, 2,
      1, 1,
    ]);
    expect(feelingById('frustrated')!.score, 2);
    expect(feelingById('angry')!.label, 'Angry');
    expect(feelingById('zzz'), isNull);
  });

  test('moodColor prefers score, then first known feeling, else null', () {
    final score4 = moodScore(4)!;
    final byScore = JournalModel(mood: 4, feelings: ['sad']);
    expect(moodColor(byScore, Brightness.light), score4.light);
    expect(moodColor(byScore, Brightness.dark), score4.dark);

    final byFeeling = JournalModel(feelings: ['zzz', 'calm']);
    expect(moodColor(byFeeling, Brightness.light), score4.light);

    expect(
      moodColor(JournalModel(feelings: ['zzz']), Brightness.light),
      isNull,
    );
    expect(moodColor(JournalModel(), Brightness.dark), isNull);
  });

  test('moodWord prefers score word, then first known feeling, else null', () {
    expect(moodWord(JournalModel(mood: 4, feelings: ['sad'])), 'Good');
    expect(moodWord(JournalModel(feelings: ['zzz', 'calm'])), 'Calm');
    expect(moodWord(JournalModel(feelings: ['zzz'])), isNull);
    expect(moodWord(JournalModel()), isNull);
  });

  test('onMoodColor picks readable text', () {
    const white = Color(0xFFFFFFFF);
    const black = Color(0xFF1B1B1B);
    expect(onMoodColor(const Color(0xFF3461C4)), white);
    expect(onMoodColor(const Color(0xFFE6E6E6)), black);
    expect(onMoodColor(const Color(0xFFF7B98A)), black);
  });

  test('moodTint is a soft blend', () {
    expectClose(
      moodTint(const Color(0xFFD0500E), Colors.white),
      const Color(0xFFF1CBB7),
    );
    expectClose(
      moodTint(const Color(0xFFF7B98A), const Color(0xFF191919)),
      const Color(0xFF5C493B),
    );
  });
}
