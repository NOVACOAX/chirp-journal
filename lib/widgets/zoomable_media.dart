import 'package:flutter/material.dart';

/// Pinch to zoom a photo or video, and with [doubleTapZoom] double-tap to
/// zoom in on the spot tapped and back out. Tells [onZoomChanged] when it
/// goes in or out of zoom, so the page around it can stop its own swipes
/// (next item, swipe to close) while the zoomed view is being panned.
class ZoomableMedia extends StatefulWidget {
  const ZoomableMedia({
    super.key,
    required this.child,
    this.onZoomChanged,
    this.doubleTapZoom = true,
    this.maxScale = 5,
  });

  final Widget child;
  final ValueChanged<bool>? onZoomChanged;

  /// Off for videos: a double-tap recogniser would hold back the single tap
  /// that plays and pauses them.
  final bool doubleTapZoom;
  final double maxScale;

  /// How far a double-tap zooms in.
  static const double doubleTapScale = 2.5;

  @override
  State<ZoomableMedia> createState() => _ZoomableMediaState();
}

class _ZoomableMediaState extends State<ZoomableMedia>
    with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  // * Made in initState: made lazily, a viewer closed before any zoom
  // * would make it in dispose, after its ticker can no longer start.
  late final AnimationController _animation;
  Animation<Matrix4>? _tween;
  Offset _doubleTapAt = Offset.zero;
  bool _zoomed = false;

  @override
  void initState() {
    super.initState();
    _animation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_onAnimate);
    _transform.addListener(_onTransform);
  }

  @override
  void dispose() {
    _animation.dispose();
    _transform.dispose();
    super.dispose();
  }

  void _onAnimate() {
    final tween = _tween;
    if (tween != null) _transform.value = tween.value;
  }

  void _onTransform() {
    final zoomed = _transform.value.getMaxScaleOnAxis() > 1.01;
    if (zoomed == _zoomed) return;
    _zoomed = zoomed;
    widget.onZoomChanged?.call(zoomed);
  }

  void _toggleZoom() {
    final Matrix4 end;
    if (_zoomed) {
      end = Matrix4.identity();
    } else {
      // * Keeps the tapped point under the finger.
      const s = ZoomableMedia.doubleTapScale;
      final p = _doubleTapAt;
      end = Matrix4.identity()
        ..translateByDouble(-p.dx * (s - 1), -p.dy * (s - 1), 0, 1)
        ..scaleByDouble(s, s, 1, 1);
    }
    _tween = Matrix4Tween(
      begin: _transform.value,
      end: end,
    ).animate(CurveTween(curve: Curves.easeOut).animate(_animation));
    _animation.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final viewer = InteractiveViewer(
      transformationController: _transform,
      minScale: 1,
      maxScale: widget.maxScale,
      onInteractionStart: (_) => _animation.stop(),
      child: widget.child,
    );
    if (!widget.doubleTapZoom) return viewer;
    return GestureDetector(
      onDoubleTapDown: (details) => _doubleTapAt = details.localPosition,
      onDoubleTap: _toggleZoom,
      child: viewer,
    );
  }
}
