import 'package:chirp_journal/services/badges.dart';
import 'package:flutter/material.dart';

/// A badge: a round medal for [kind] in the colour of [tier], or a faded
/// grey one when [tier] is null (not earned yet).
///
/// Placeholder body. The constructor is the contract the rest of the app
/// builds on; [animate] and [phase] are for the final artwork.
class BadgeArt extends StatelessWidget {
  const BadgeArt({
    super.key,
    required this.kind,
    this.tier,
    this.size = 80,
    this.animate = true,
    this.phase = Duration.zero,
  });

  final BadgeKind kind;
  final BadgeTier? tier;
  final double size;
  final bool animate;
  final Duration phase;

  static const _bronze = Color(0xFFC47F3E);
  static const _silver = Color(0xFFB9C3CF);
  static const _gold = Color(0xFFF2C230);

  static Color _colour(BadgeTier tier) => switch (tier) {
    BadgeTier.bronze => _bronze,
    BadgeTier.silver => _silver,
    BadgeTier.gold => _gold,
  };

  static IconData _icon(BadgeKind kind) => switch (kind) {
    BadgeKind.streak => Icons.local_fire_department,
    BadgeKind.entries => Icons.edit,
    BadgeKind.moods => Icons.mood,
    BadgeKind.photos => Icons.photo,
    BadgeKind.prompts => Icons.lightbulb,
    BadgeKind.weekends => Icons.weekend,
  };

  @override
  Widget build(BuildContext context) {
    final t = tier;
    final base = t == null ? Colors.grey : _colour(t);
    final fill = t == null ? base.withValues(alpha: 0.35) : base;
    final ink = ThemeData.estimateBrightnessForColor(fill) == Brightness.dark
        ? Colors.white
        : Colors.black87;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
      child: Icon(
        _icon(kind),
        size: size * 0.55,
        color: t == null ? ink.withValues(alpha: 0.6) : ink,
      ),
    );
  }
}
