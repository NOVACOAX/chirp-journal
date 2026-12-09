import 'dart:async';
import 'dart:ui' as ui;

import 'package:chirp_journal/services/nib_rhymes.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:chirp_journal/widgets/rant/crumple_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// How long the page crumples and then flies off.
final Duration _tossDuration = crumpleDuration + tossDuration;

/// How long Nib and the rhyme take to fade in.
const Duration _nibFade = Duration(milliseconds: 500);
const Duration _nibFadeReduced = Duration(milliseconds: 250);

/// How long the rhyme stays before closing by itself.
const Duration _rhymeShown = Duration(milliseconds: 2500);

enum _Phase { page, toss, nib }

/// Lets a rant go: [page] crumples into a paper ball that arcs off the right
/// edge, then Nib says a short [rhyme]. [onDone] fires once, after the rhyme
/// has shown a while or when it is tapped. A tap before that skips ahead to
/// Nib.
///
/// With reduced motion it fades straight to Nib.
class LetGoAnimation extends StatefulWidget {
  const LetGoAnimation({
    super.key,
    required this.page,
    required this.onDone,
    this.rhyme,
  });

  /// What gets crumpled: the paper and writing, without toolbars. It is
  /// shown for one frame, snapshotted, then drawn by the crumple.
  final Widget page;

  final VoidCallback onDone;

  /// What Nib says. Defaults to a [pickRhyme], never the one shown last.
  final String? rhyme;

  @override
  State<LetGoAnimation> createState() => _LetGoAnimationState();
}

class _LetGoAnimationState extends State<LetGoAnimation>
    with TickerProviderStateMixin {
  /// The rhyme shown last time, so the next let-go says something else.
  static String? _lastRhyme;

  late final String _rhyme;
  final _pageKey = GlobalKey();
  final _shape = CrumpleShape();
  late final AnimationController _toss = AnimationController(
    vsync: this,
    duration: _tossDuration,
  )..addStatusListener(_onTossStatus);
  late final AnimationController _fade = AnimationController(vsync: this);

  _Phase _phase = _Phase.page;
  bool _started = false;
  bool _reduced = false;
  bool _done = false;
  ui.Image? _image;
  ImageShader? _pageShader;
  Timer? _closeTimer;

  @override
  void initState() {
    super.initState();
    _rhyme = widget.rhyme ?? pickRhyme(last: _lastRhyme);
    _lastRhyme = _rhyme;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (_reduced) {
      _phase = _Phase.nib;
      _startNib();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _snapshot());
    }
  }

  void _snapshot() {
    if (!mounted || _phase != _Phase.page) return;
    final boundary = _pageKey.currentContext?.findRenderObject();
    if (boundary is RenderRepaintBoundary &&
        boundary.hasSize &&
        !boundary.size.isEmpty) {
      final ratio = MediaQuery.devicePixelRatioOf(context);
      try {
        // Sync, so the crumple's first frame follows the page's directly.
        final image = boundary.toImageSync(pixelRatio: ratio);
        _image = image;
        _pageShader = CrumplePainter.pageShader(image, ratio);
      } catch (_) {
        // No snapshot: crumple a plain sheet instead.
      }
      _shape.content = _writingIn(boundary);
    }
    setState(() => _phase = _Phase.toss);
    _toss.forward();
  }

  /// The box around the text and pictures drawn inside [boundary], so the
  /// crumple can fold the writing last. Null if there is none.
  static Rect? _writingIn(RenderRepaintBoundary boundary) {
    final page = Offset.zero & boundary.size;
    Rect? found;
    void add(RenderBox box, Rect local) {
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(boundary),
        local,
      ).intersect(page);
      if (rect.isEmpty) return;
      found = found?.expandToInclude(rect) ?? rect;
    }

    void visit(RenderObject object) {
      if (object is RenderParagraph && object.hasSize) {
        // Just the glyphs, not the paragraph's full width.
        final length = object.text.toPlainText().length;
        for (final box in object.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: length),
        )) {
          add(object, box.toRect());
        }
        return;
      }
      if (object is RenderImage && object.hasSize) {
        add(object, Offset.zero & object.size);
        return;
      }
      object.visitChildren(visit);
    }

    boundary.visitChildren(visit);
    return found;
  }

  void _onTossStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _showNib();
  }

  void _showNib() {
    if (_phase == _Phase.nib || !mounted) return;
    _toss.stop();
    setState(() => _phase = _Phase.nib);
    _startNib();
  }

  void _startNib() {
    final fade = _reduced ? _nibFadeReduced : _nibFade;
    _fade
      ..duration = fade
      ..forward();
    _closeTimer = Timer(fade + _rhymeShown, _finish);
  }

  void _onTap() {
    if (_phase == _Phase.nib) {
      _finish();
    } else {
      _showNib();
    }
  }

  void _finish() {
    _closeTimer?.cancel();
    if (_done || !mounted) return;
    _done = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _closeTimer?.cancel();
    _toss.dispose();
    _fade.dispose();
    _shape.dispose();
    _pageShader?.dispose();
    _image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final Widget child = switch (_phase) {
      _Phase.page => RepaintBoundary(
        key: _pageKey,
        child: IgnorePointer(
          child: ColoredBox(color: scheme.surface, child: widget.page),
        ),
      ),
      _Phase.toss => CustomPaint(
        painter: CrumplePainter(
          progress: _toss,
          shape: _shape,
          page: _pageShader,
          paper: scheme.surface,
          ink: scheme.outline,
        ),
      ),
      _Phase.nib => _nib(context),
    };
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _onTap,
      child: ColoredBox(
        color: scheme.surfaceContainerLow,
        child: SizedBox.expand(child: child),
      ),
    );
  }

  Widget _nib(BuildContext context) {
    final theme = Theme.of(context);
    final nibIn = CurvedAnimation(
      parent: _fade,
      curve: const Interval(0, 0.7, curve: Curves.easeOutCubic),
    );
    final rhymeIn = CurvedAnimation(
      parent: _fade,
      curve: const Interval(0.35, 1, curve: Curves.easeOut),
    );
    Widget rise(Animation<double> a, Widget child) => _reduced
        ? FadeTransition(opacity: a, child: child)
        : FadeTransition(
            opacity: a,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.12),
                end: Offset.zero,
              ).animate(a),
              child: child,
            ),
          );

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            rise(
              nibIn,
              const NibMascot.expression(NibExpression.happy, size: 160),
            ),
            const SizedBox(height: 20),
            rise(
              rhymeIn,
              Semantics(
                liveRegion: true,
                child: Text(
                  _rhyme,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    height: 1.5,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
