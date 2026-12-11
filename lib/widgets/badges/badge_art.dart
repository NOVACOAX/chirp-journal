// Badge art. Artwork, licensed like Nib under CC BY-NC-SA 4.0,
// not the GPL: no commercial use. See NOTICE.md.

import 'package:chirp_journal/services/badges.dart';
import 'package:chirp_journal/widgets/badges/badge_painter.dart';
import 'package:flutter/material.dart';

/// A badge: the trinket for [kind] in the metal of [tier], tucked in Nib's
/// nest, or the same drawing in faded greys when [tier] is null (not earned
/// yet).
///
/// An earned badge glints and twinkles while [animate] is on, the phone's
/// "Remove animations" setting is off and it is on screen. [phase] offsets
/// where its motion starts, so a grid of badges doesn't pulse in step.
///
/// In a dark theme the badge sits on a soft paper disc so it still reads.
class BadgeArt extends StatefulWidget {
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

  @override
  State<BadgeArt> createState() => _BadgeArtState();
}

class _BadgeArtState extends State<BadgeArt>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion;

  bool _running = false;

  @override
  void initState() {
    super.initState();
    _motion = AnimationController(vsync: this, duration: badgeMotionLoop);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(BadgeArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  /// Starts or stops the motion to match the badge and the settings.
  void _sync() {
    final run =
        widget.tier != null &&
        widget.animate &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false) &&
        TickerMode.valuesOf(context).enabled;
    if (run == _running) return;
    _running = run;
    if (run) {
      _motion.repeat();
    } else {
      _motion.stop();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // * Its own layer, so the glint repaints the badge and nothing around it.
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: widget.size,
        child: CustomPaint(
          painter: BadgePainter(
            kind: widget.kind,
            tier: widget.tier,
            motion: _running ? _motion : null,
            phase: widget.phase,
            disc: Theme.of(context).brightness == Brightness.dark,
          ),
        ),
      ),
    );
  }
}
