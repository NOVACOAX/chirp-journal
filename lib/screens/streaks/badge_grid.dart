import 'package:chirp_journal/services/badges.dart';
import 'package:chirp_journal/widgets/badges/badge_art.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

String tierName(BadgeTier tier) => switch (tier) {
  BadgeTier.bronze => 'Bronze',
  BadgeTier.silver => 'Silver',
  BadgeTier.gold => 'Gold',
};

String _date(int millis) => DateFormat(
  'd MMM yyyy',
).format(DateTime.fromMillisecondsSinceEpoch(millis));

/// The six badges, each at its best earned tier (or greyed when none is
/// earned yet) with progress to the next tier. Tapping one shows what each
/// tier is for and when it was earned.
///
/// [earned] is badge id to earned time in UTC milliseconds. Ids that don't
/// name a badge (from a hand-edited import) match no tile, so they're
/// ignored.
class BadgeGrid extends StatelessWidget {
  const BadgeGrid({super.key, required this.counts, required this.earned});

  final Map<BadgeKind, int> counts;
  final Map<String, int> earned;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 330 ? 3 : 2;
        const gap = 12.0;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: 20,
          children: [
            for (final (i, kind) in BadgeKind.values.indexed)
              SizedBox(
                width: width,
                child: _BadgeTile(
                  kind: kind,
                  count: counts[kind] ?? 0,
                  earned: earned,
                  phase: Duration(milliseconds: 700 * i),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _BadgeTile extends StatelessWidget {
  const _BadgeTile({
    required this.kind,
    required this.count,
    required this.earned,
    required this.phase,
  });

  final BadgeKind kind;
  final int count;
  final Map<String, int> earned;
  final Duration phase;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final top = topTier(kind, earned);
    final next = top == null
        ? BadgeTier.bronze
        : top == BadgeTier.gold
        ? null
        : BadgeTier.values[top.index + 1];
    final at = top == null ? null : earned[badgeId(kind, top)];
    // * The best tier the count has reached that isn't stored yet. It is
    // * stored at the next check; till then the tile says so, without a bar.
    final reached = _reachedUnstored(top);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final semantics = [
      badgeTitle(kind),
      if (top == null)
        'not earned yet'
      else ...[
        tierName(top).toLowerCase(),
        if (at != null) 'earned ${_date(at)}',
      ],
      if (reached != null)
        '${tierName(reached).toLowerCase()} reached'
      else if (next != null)
        _progressLabel(next),
    ].join(', ');
    void open() => _showBadge(context, kind, count, earned);

    return Semantics(
      button: true,
      label: semantics,
      onTap: open,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          child: Column(
            children: [
              BadgeArt(kind: kind, tier: top, size: 76, phase: phase),
              const SizedBox(height: 8),
              Text(
                badgeTitle(kind),
                textAlign: TextAlign.center,
                style: theme.textTheme.labelLarge,
              ),
              if (top != null) ...[
                const SizedBox(height: 2),
                Text(tierName(top), textAlign: TextAlign.center, style: muted),
                if (at != null)
                  Text(_date(at), textAlign: TextAlign.center, style: muted),
              ],
              if (reached != null) ...[
                const SizedBox(height: 8),
                Text(
                  '${tierName(reached)} reached',
                  textAlign: TextAlign.center,
                  style: muted,
                ),
              ] else if (next != null) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: LinearProgressIndicator(
                    value: count / _threshold(next),
                    minHeight: 4,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '$count / ${_threshold(next)}',
                  textAlign: TextAlign.center,
                  style: muted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  int _threshold(BadgeTier tier) => badgeThresholds[kind]![tier.index];

  /// The highest tier above [top] that [count] has reached, or null.
  BadgeTier? _reachedUnstored(BadgeTier? top) {
    for (final tier in BadgeTier.values.reversed) {
      if (top != null && tier.index <= top.index) return null;
      if (count >= _threshold(tier)) return tier;
    }
    return null;
  }

  String _progressLabel(BadgeTier tier) =>
      '$count of ${_threshold(tier)} for ${tierName(tier).toLowerCase()}';
}

void _showBadge(
  BuildContext context,
  BadgeKind kind,
  int count,
  Map<String, int> earned,
) {
  final top = topTier(kind, earned);
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) {
      final theme = Theme.of(sheet);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BadgeArt(kind: kind, tier: top, size: 120),
              const SizedBox(height: 12),
              Text(badgeTitle(kind), style: theme.textTheme.titleLarge),
              const SizedBox(height: 16),
              for (final tier in BadgeTier.values)
                _TierRow(
                  kind: kind,
                  tier: tier,
                  count: count,
                  // * A higher tier is only stored with the lower ones, but
                  // * count it earned anyway should one be missing.
                  earned: top != null && tier.index <= top.index,
                  earnedAt: earned[badgeId(kind, tier)],
                ),
            ],
          ),
        ),
      );
    },
  );
}

class _TierRow extends StatelessWidget {
  const _TierRow({
    required this.kind,
    required this.tier,
    required this.count,
    required this.earned,
    required this.earnedAt,
  });

  final BadgeKind kind;
  final BadgeTier tier;
  final int count;
  final bool earned;
  final int? earnedAt;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final threshold = badgeThresholds[kind]![tier.index];
    final status = earned
        ? (earnedAt == null ? 'Earned' : 'Earned ${_date(earnedAt!)}')
        : count >= threshold
        ? 'Reached'
        : '$count / $threshold so far';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2, right: 12),
            child: Icon(
              earned ? Icons.check_circle : Icons.radio_button_unchecked,
              size: 20,
              color: earned
                  ? theme.colorScheme.primary
                  : theme.colorScheme.outline,
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tierName(tier), style: theme.textTheme.titleSmall),
                Text(
                  badgeDescription(kind, tier),
                  style: theme.textTheme.bodyMedium,
                ),
                Text(
                  status,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
