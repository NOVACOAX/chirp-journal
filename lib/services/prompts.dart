import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/services/prompt_library.dart';

/// Which way today's prompt leans, from the writer's most recent mood. Never
/// shown to the user.
enum MoodLean { low, middle, high, none }

/// The topics today's prompt can come from for each lean. Looking back is
/// left out after a recent mood: after a hard day it risks dwelling on it,
/// and after a good one savouring covers it.
const Map<MoodLean, Set<PromptTopic>> leanTopics = {
  MoodLean.low: {
    PromptTopic.gratitude,
    PromptTopic.smallJoys,
    PromptTopic.comfort,
  },
  MoodLean.middle: {
    PromptTopic.noticing,
    PromptTopic.curiosity,
    PromptTopic.people,
  },
  MoodLean.high: {
    PromptTopic.savouring,
    PromptTopic.lookingAhead,
    PromptTopic.people,
  },
  MoodLean.none: {...PromptTopic.values},
};

const Duration _moodWindow = Duration(days: 3);
const Duration _repeatWindow = Duration(days: 90);

/// The lean from the most recent entry in the 3 days up to [now] that has
/// a score, or failing that a known feeling. Deleted and vault entries
/// don't count.
MoodLean moodLean(Iterable<JournalModel> entries, DateTime now) {
  final from = now.subtract(_moodWindow);
  JournalModel? latest;
  int? latestScore;
  for (final e in entries) {
    final at = e.timestamp;
    if (at == null || e.isDeleted || e.privacyLevel != 0) continue;
    if (at.isBefore(from) || at.isAfter(now)) continue;
    final score = _score(e);
    if (score == null) continue;
    if (latest == null || at.isAfter(latest.timestamp!)) {
      latest = e;
      latestScore = score;
    }
  }
  return switch (latestScore) {
    null => MoodLean.none,
    <= 2 => MoodLean.low,
    3 => MoodLean.middle,
    _ => MoodLean.high,
  };
}

int? _score(JournalModel e) {
  final score = moodScore(e.mood);
  if (score != null) return score.value;
  for (final id in e.feelings) {
    final f = feelingById(id);
    if (f != null) return f.score;
  }
  return null;
}

/// Prompts in [lean]'s topics, in library order.
List<Prompt> promptPool(MoodLean lean) {
  final topics = leanTopics[lean]!;
  return [
    for (final p in prompts)
      if (topics.contains(p.topic)) p,
  ];
}

/// Local days since 2020-01-01. Counted on UTC dates so a daylight-saving
/// change can't shift it.
int promptDayNumber(DateTime day) => DateTime.utc(
  day.year,
  day.month,
  day.day,
).difference(DateTime.utc(2020)).inDays;

/// Today's prompt for [day]: from [lean]'s topics, skipping prompts used
/// by any entry outside the vault in the 90 days before it, so the prompt
/// never changes on unlock. The same inputs always give the same prompt,
/// on every device.
Prompt promptForDay(
  DateTime day, {
  required MoodLean lean,
  required Iterable<JournalModel> entries,
}) {
  final start = DateTime(day.year, day.month, day.day);
  final from = start.subtract(_repeatWindow);
  final used = <String>{
    for (final e in entries)
      if (e.promptId != null &&
          e.privacyLevel == 0 &&
          e.timestamp != null &&
          !e.timestamp!.isBefore(from) &&
          e.timestamp!.isBefore(start))
        e.promptId!,
  };
  final full = promptPool(lean);
  final fresh = [
    for (final p in full)
      if (!used.contains(p.id)) p,
  ];
  final pool = fresh.isEmpty ? full : fresh;
  // * A prime step spreads consecutive days across the pool, so topics
  // * don't clump the way they would walking it in list order.
  final step = pool.length % 37 == 0 ? 41 : 37;
  return pool[(promptDayNumber(day) * step) % pool.length];
}

/// The order the blank page's shuffle walks: [first], then the rest of
/// [lean]'s pool after it (wrapping round), then every other prompt in
/// library order.
List<Prompt> shuffleOrder(Prompt first, MoodLean lean) {
  final pool = promptPool(lean);
  final start = pool.indexOf(first);
  final order = <Prompt>[first];
  if (start >= 0) {
    for (var i = 1; i < pool.length; i++) {
      order.add(pool[(start + i) % pool.length]);
    }
  } else {
    order.addAll(pool);
  }
  for (final p in prompts) {
    if (!order.contains(p)) order.add(p);
  }
  return order;
}
