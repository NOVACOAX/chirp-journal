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

  // * Drawing units from NibMascot's painter: close-up view is 340 square
  // * starting (86, 28), full view is 528 square starting (-8, -8). The
  // * close-up's centre (256, 198) is the chip centre; _headX/_headY are
  // * that point's offset inside the full view box.
  static const double _closeUpSide = 340;
  static const double _fullSide = 528;
  static const double _headX = 256 + 8;
  static const double _headY = 198 + 8;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mood = moodScore(score) ?? moodScores[2];
    final color = mood.color(theme.brightness);
    // * Nib is drawn whole (nothing cropped or clipped): the full-body view
    // * is scaled and offset so the head sits exactly where the head-only
    // * close-up view puts it, and the body/tail spill out of the chip.
    final scale = size * 0.86 / _closeUpSide;
    final nibSide = _fullSide * scale;
    final nib = NibMascot.expression(
      mood.face,
      size: nibSide,
      semanticLabel: null,
    );
    final media = MediaQuery.maybeOf(context) ?? const MediaQueryData();
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.none,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: moodTint(color, surface ?? theme.colorScheme.surface),
        border: selected ? Border.all(color: color, width: 1.5) : null,
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: size / 2 - _headX * scale,
            top: size / 2 - _headY * scale,
            width: nibSide,
            height: nibSide,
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
          ),
        ],
      ),
    );
  }
}
