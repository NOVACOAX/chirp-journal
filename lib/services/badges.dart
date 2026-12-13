import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/streaks.dart';

/// What badges are for and how they are counted. Pure Dart, so it can be
/// tested with plain lists.

enum BadgeKind { streak, entries, moods, photos, prompts, weekends }

enum BadgeTier { bronze, silver, gold }

/// The count that earns bronze, silver and gold for each kind.
const Map<BadgeKind, List<int>> badgeThresholds = {
  BadgeKind.streak: [7, 30, 100],
  BadgeKind.entries: [10, 100, 500],
  BadgeKind.moods: [7, 30, 100],
  BadgeKind.photos: [10, 100, 500],
  BadgeKind.prompts: [5, 25, 100],
  BadgeKind.weekends: [4, 12, 52],
};

/// The stored id of a badge, like `entries-1` (the tier's index plus one).
String badgeId(BadgeKind kind, BadgeTier tier) =>
    '${kind.name}-${tier.index + 1}';

/// The kind and tier an id from [badgeId] names, or null for anything else.
({BadgeKind kind, BadgeTier tier})? parseBadgeId(String id) {
  final dash = id.lastIndexOf('-');
  if (dash <= 0) return null;
  final kindName = id.substring(0, dash);
  final n = int.tryParse(id.substring(dash + 1));
  if (n == null || n < 1 || n > BadgeTier.values.length) return null;
  for (final kind in BadgeKind.values) {
    if (kind.name == kindName) {
      return (kind: kind, tier: BadgeTier.values[n - 1]);
    }
  }
  return null;
}

/// How far along each kind is: the longest streak, live entries (private
/// ones too), days with a mood, photos, entries made from a prompt, and
/// weekends with a written Saturday or Sunday.
Map<BadgeKind, int> badgeCounts(
  Iterable<JournalModel> entries,
  StreakState streak,
) {
  var live = 0, photos = 0, prompts = 0;
  final moodDays = <DateTime>{};
  for (final entry in entries) {
    // * A clip counts for day-based badges only, through the streak.
    // * Nothing the vault hides counts, so a count never gives it away.
    if (entry.isDeleted || entry.isClip || entry.hiddenByVault) continue;
    live++;
    photos += entry.images?.length ?? 0;
    if (entry.promptId != null) prompts++;
    final at = entry.timestamp?.toLocal();
    if (entry.mood != null && at != null) {
      moodDays.add(DateTime(at.year, at.month, at.day));
    }
  }
  // * A Sunday belongs to the weekend that began the day before.
  final weekends = <DateTime>{};
  for (final MapEntry(key: day, value: how) in streak.days.entries) {
    if (how != StreakDay.written) continue;
    if (day.weekday == DateTime.saturday) {
      weekends.add(DateTime(day.year, day.month, day.day));
    } else if (day.weekday == DateTime.sunday) {
      weekends.add(DateTime(day.year, day.month, day.day - 1));
    }
  }
  return {
    BadgeKind.streak: streak.longest,
    BadgeKind.entries: live,
    BadgeKind.moods: moodDays.length,
    BadgeKind.photos: photos,
    BadgeKind.prompts: prompts,
    BadgeKind.weekends: weekends.length,
  };
}

/// The ids of every badge the [counts] have reached.
Set<String> reachedBadges(Map<BadgeKind, int> counts) {
  final reached = <String>{};
  for (final kind in BadgeKind.values) {
    final count = counts[kind] ?? 0;
    final at = badgeThresholds[kind]!;
    for (final tier in BadgeTier.values) {
      if (count >= at[tier.index]) reached.add(badgeId(kind, tier));
    }
  }
  return reached;
}

/// The best tier of [kind] in [earned] (badge id to the time it was
/// earned), or null when none.
BadgeTier? topTier(BadgeKind kind, Map<String, int> earned) {
  for (final tier in BadgeTier.values.reversed) {
    if (earned.containsKey(badgeId(kind, tier))) return tier;
  }
  return null;
}

/// Both sets of earned badges together. A badge on both keeps the earlier
/// time.
Map<String, int> mergeEarned(Map<String, int> a, Map<String, int> b) {
  final merged = Map<String, int>.of(a);
  b.forEach((id, at) {
    final have = merged[id];
    if (have == null || at < have) merged[id] = at;
  });
  return merged;
}

String badgeTitle(BadgeKind kind) => switch (kind) {
  BadgeKind.streak => 'Steady flame',
  BadgeKind.entries => 'Page turner',
  BadgeKind.moods => 'Mood watcher',
  BadgeKind.photos => 'Picture keeper',
  BadgeKind.prompts => 'Prompt follower',
  BadgeKind.weekends => 'Weekend writer',
};

String badgeDescription(BadgeKind kind, BadgeTier tier) {
  final n = badgeThresholds[kind]![tier.index];
  return switch (kind) {
    BadgeKind.streak => 'Wrote $n days in a row.',
    BadgeKind.entries => 'Kept $n entries.',
    BadgeKind.moods => 'Noted how you felt on $n different days.',
    BadgeKind.photos => 'Added $n photos to your entries.',
    BadgeKind.prompts => 'Wrote $n entries from a prompt.',
    BadgeKind.weekends => 'Wrote on $n weekends.',
  };
}
