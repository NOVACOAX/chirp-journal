import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:flutter/foundation.dart';

/// `JournalModel.backgroundId` for an entry whose background is switched off.
/// `null` means automatic; any other value (a future style) is treated as
/// automatic too.
const String backgroundNone = 'none';

/// The most feeling doodles mixed into one background.
const int _maxFeelings = 3;

/// What an entry's mood background draws.
@immutable
class MoodScene {
  const MoodScene({
    required this.score,
    required this.feelings,
    required this.seed,
  });

  /// 1-5: picks the doodle set and colour.
  final int score;

  /// Known feeling ids, in stored order, at most three.
  final List<String> feelings;

  /// Fixes the layout, so an entry looks the same every time.
  final int seed;

  @override
  bool operator ==(Object other) =>
      other is MoodScene &&
      other.score == score &&
      other.seed == seed &&
      listEquals(other.feelings, feelings);

  @override
  int get hashCode => Object.hash(score, seed, Object.hashAll(feelings));
}

/// The background for [entry], or null when none should be drawn: the
/// setting is off, the entry switched it off, or it has no known mood.
MoodScene? moodScene(JournalModel entry, {required bool settingOn}) {
  if (!settingOn || entry.backgroundId == backgroundNone) return null;
  final known = [
    for (final id in entry.feelings)
      if (feelingById(id) != null) id,
  ];
  final score =
      moodScore(entry.mood)?.value ??
      (known.isEmpty ? null : feelingById(known.first)!.score);
  if (score == null) return null;
  return MoodScene(
    score: score,
    feelings: known.take(_maxFeelings).toList(growable: false),
    seed: stableSeed(entry.id ?? ''),
  );
}

/// 32-bit FNV-1a over [id]'s code units. Unlike `String.hashCode`, it is the
/// same on every run and every device.
int stableSeed(String id) {
  var hash = 0x811c9dc5;
  for (final unit in id.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}
