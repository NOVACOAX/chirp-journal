import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';

/// Nib's face for a mood score in a soft round chip.
///
/// The fill is the score colour tinted over [surface] (the theme's surface
/// by default); [selected] adds a ring in the full score colour. The face is
/// a still frame unless [animate] is set.
class MoodFace extends StatelessWidget {
  const MoodFace({
    super.key,
    required this.score,
    this.size = 40,
    this.animate = false,
    this.selected = false,
    this.surface,
  });

  /// 1 (awful) to 5 (great).
  final int score;
  final double size;
  final bool animate;
  final bool selected;

  /// What the chip sits on, for the tint. Defaults to `colorScheme.surface`.
  final Color? surface;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mood = moodScore(score) ?? moodScores[2];
    final color = mood.color(theme.brightness);
    final nib = NibMascot.expression(
      mood.face,
      closeUp: true,
      size: size * 0.86,
      semanticLabel: null,
    );
    final media = MediaQuery.maybeOf(context) ?? const MediaQueryData();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: moodTint(color, surface ?? theme.colorScheme.surface),
        border: selected ? Border.all(color: color, width: 1.5) : null,
      ),
      child: ExcludeSemantics(
        // * Reduce-motion mode is how Nib draws its resting frame without
        // * ticking, so a still face costs nothing. Always wrapping keeps
        // * Nib's state when [animate] flips, so it blends instead of resetting.
        child: MediaQuery(
          data: media.copyWith(
            disableAnimations: !animate || media.disableAnimations,
          ),
          child: nib,
        ),
      ),
    );
  }
}
