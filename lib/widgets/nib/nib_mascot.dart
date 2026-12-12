// Nib the magpie. Licensed under CC BY-NC-SA 4.0, not the GPL: no
// commercial use. See NOTICE.md.

import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

part 'src/nib_clips.dart';
part 'src/nib_expressions.dart';
part 'src/nib_painter.dart';

/// Anything Nib can play: a [NibAnimation] or a [NibExpression].
sealed class NibMotion {}

/// Nib's animations. See mascot/README.md ("Animations") for where each fits.
enum NibAnimation implements NibMotion {
  /// Neutral resting state: breathes, blinks, glances around. Loops.
  idle,

  /// Waves once, then idles. Onboarding, welcome, sign-in.
  hello,

  /// Writes line after line in an open journal. Loops. Editor tips, reminders.
  writing,

  /// Hops with the journal, happy eyes, sparkles. One-shot. Entry saved.
  saved,

  /// Holds up a spinning gold shiny. Loops. Memories, "on this day".
  shiny,

  /// Jumps and flaps, confetti burst. One-shot. Streaks, milestones.
  celebrate,

  /// Taps chin, thought bubbles pulse. Loops. Loading, prompts.
  thinking,

  /// Flaps in place with speed lines. Loops. Backup/sync in progress.
  flying,

  /// Hugs a beating heart. Loops. Favourites, thank-yous.
  love,

  /// Sleeps on the journal, Zs float up. Loops. Night, quiet hours.
  sleeping,

  /// Worried shrug and a sweat drop. Loops. Errors, offline.
  oops,

  /// Pops up over a ledge, then looks around. Loops. Empty states.
  peek,
}

/// Nib's facial expressions, each a looping full-body animation.
enum NibExpression implements NibMotion {
  /// Cheerful bop: sways on the beat, bounces, wags, squint-smiles.
  happy,

  /// Giggling: squinty eyes, chirping, little bounces.
  joyful,

  /// Head tilt, one wide eye, a bobbing question mark.
  curious,

  /// Jolts upright, wide eyes, "o" beak, wings out, exclamation marks.
  surprised,

  /// Pulsing star eyes, fluttering wings, sparkles.
  starstruck,

  /// Beating heart eyes, hugging itself, hearts float up.
  love,

  /// Winks with a chirp and a wing flourish.
  wink,

  /// Chin up, eyes closed, wings on hips.
  proud,

  /// Looks away, sneaks a glance at you, wings tucked.
  shy,

  /// Eyelids droop, nods off, jerks awake.
  sleepy,

  /// Sad eyes, drooping tail, a tear rolls down.
  sad,

  /// Narrowed eyes, two firm nods, wings ready.
  determined,
}

/// Drives a [NibMascot]: switch motions, chain them, or react and come back.
/// Every switch blends smoothly from wherever Nib is.
///
/// ```dart
/// final nib = NibController();
/// NibMascot(controller: nib)                      // starts idle
///
/// nib.react(NibAnimation.celebrate);              // celebrate, then back to idle
///
/// await nib.play(NibAnimation.celebrate);         // or step by step:
/// await nib.play(NibAnimation.idle, cycles: 1);
/// nib.play(NibExpression.happy);                  // loops until the next play
///
/// nib.sequence([NibAnimation.celebrate, NibAnimation.idle, NibExpression.happy]);
/// ```
class NibController {
  _NibMascotState? _state;
  _Request? _pending;
  int _generation = 0;

  /// The motion playing now (or queued to play once the widget is built).
  NibMotion? get current => _state?._req.motion ?? _pending?.motion;

  /// Switches to [motion], blending from the current pose.
  ///
  /// - [repeat] overrides whether it loops (one-shots like `celebrate` play
  ///   once by default and then hold their last pose).
  /// - [cycles] / [duration] limit a looping motion: the returned future
  ///   completes once it has played that long (finishing the current cycle).
  ///   It keeps looping afterwards until something else is played.
  /// - [then] plays next, automatically, when this one completes.
  ///
  /// The future completes when the motion finishes, hits its limit, or is
  /// interrupted by another [play]. A plain loop completes only when interrupted.
  Future<void> play(
    NibMotion motion, {
    bool? repeat,
    int? cycles,
    Duration? duration,
    NibMotion? then,
  }) {
    _generation++;
    final r = _Request(
      motion,
      repeat: repeat,
      cycles: cycles,
      duration: duration,
      then: then,
    );
    final s = _state;
    if (s != null) {
      s._play(r);
    } else {
      _pending?.finish();
      _pending = r;
    }
    return r.done.future;
  }

  /// Plays [motion] once, then blends back to whatever was playing before.
  Future<void> react(NibMotion motion) {
    final back = current ?? NibAnimation.idle;
    return play(
      motion,
      repeat: false,
      then: back == motion ? NibAnimation.idle : back,
    );
  }

  /// Plays each motion in turn: one-shots to the end, loops for one cycle
  /// (or [loopCycles]); the last one keeps going. Stops early if anything
  /// else is played meanwhile.
  Future<void> sequence(List<NibMotion> motions, {int loopCycles = 1}) async {
    for (var i = 0; i < motions.length; i++) {
      final m = motions[i];
      final loops = NibMascot._clipFor(m).repeat;
      final last = i == motions.length - 1;
      final done = play(m, cycles: loops && !last ? loopCycles : null);
      final generation = _generation;
      if (last && loops) return;
      await done;
      if (generation != _generation) return; // someone else took over
    }
  }

  void _attach(_NibMascotState s) => _state = s;

  void _detach(_NibMascotState s) {
    if (_state == s) _state = null;
  }

  _Request? _takePending() {
    final p = _pending;
    _pending = null;
    return p;
  }
}

class _Request {
  _Request(this.motion, {this.repeat, this.cycles, this.duration, this.then});

  final NibMotion motion;
  final bool? repeat;
  final int? cycles;
  final Duration? duration;
  final NibMotion? then;
  final Completer<void> done = Completer<void>();

  void finish() {
    if (!done.isCompleted) done.complete();
  }
}

const Duration _blendDuration = Duration(milliseconds: 320);

/// Nib the magpie, animated and drawn in code — no image assets needed.
///
/// ```dart
/// const NibMascot(animation: NibAnimation.peek, size: 180)
/// const NibMascot.expression(NibExpression.curious, size: 140)
/// const NibMascot.expression(NibExpression.wink, closeUp: true, size: 40) // avatar
/// ```
///
/// Changing [animation] / [expression] blends smoothly to the new motion. For
/// chaining ("celebrate, then idle, then happy") use a [NibController].
///
/// In dark themes Nib gets a white sticker outline automatically so the
/// black plumage stays visible; force it with [sticker].
class NibMascot extends StatefulWidget {
  const NibMascot({
    super.key,
    this.animation = NibAnimation.idle,
    this.controller,
    this.size = 160,
    this.repeat,
    this.sticker,
    this.onComplete,
    this.semanticLabel = 'Nib the magpie',
  }) : expression = null,
       closeUp = false;

  /// Nib showing one of the [NibExpression]s, full body by default.
  const NibMascot.expression(
    NibExpression this.expression, {
    super.key,
    this.controller,
    this.closeUp = false,
    this.size = 160,
    this.repeat,
    this.sticker,
    this.onComplete,
    this.semanticLabel = 'Nib the magpie',
  }) : animation = NibAnimation.idle;

  /// Starting motion (and the motion to switch to when this changes).
  final NibAnimation animation;

  /// When set, plays this expression instead of [animation].
  final NibExpression? expression;

  /// Play, chain and react from code. Optional.
  final NibController? controller;

  /// Crop to head and shoulders — for avatars, notifications and reactions
  /// at small sizes (works down to 40px).
  final bool closeUp;

  /// Width and height in logical pixels. Full poses read well from 96 up.
  final double size;

  /// Loop the motion? Defaults per motion: [NibAnimation.hello],
  /// [NibAnimation.saved] and [NibAnimation.celebrate] play once and settle;
  /// the rest loop.
  final bool? repeat;

  /// White cut-out outline. `null` = on in dark theme, off in light.
  final bool? sticker;

  /// Called whenever a non-repeating motion finishes.
  final VoidCallback? onComplete;

  final String? semanticLabel;

  NibMotion get _motion => expression ?? animation;

  /// Renders one frame without animating — for tests, previews and exports.
  @visibleForTesting
  static Widget frameAt(
    NibAnimation animation,
    double t, {
    NibExpression? expression,
    bool closeUp = false,
    bool intro = false,
    double? ambient,
    bool sticker = false,
    double size = 240,
  }) {
    final clip = _clipFor(expression ?? animation);
    var frame = intro && clip.introFrame != null
        ? clip.introFrame!(t)
        : clip.frame(t);
    if (ambient != null && clip.ambient) frame = _withAmbient(frame, ambient);
    return CustomPaint(
      size: Size.square(size),
      painter: _NibPainter(
        frame,
        sticker ? NibColors.paper : null,
        _viewFor(expression, closeUp),
      ),
    );
  }

  /// Paints [expression] at rest into [size] on [canvas], for images made
  /// outside the widget tree (the PDF's mood faces, the movie's outro).
  /// [outline] is the sticker outline colour, for dark backgrounds.
  static void paintStill(
    Canvas canvas,
    Size size,
    NibExpression expression, {
    bool closeUp = true,
    Color? outline,
  }) {
    final clip = _clipFor(expression);
    _NibPainter(
      clip.frame(clip.rest),
      outline,
      _viewFor(expression, closeUp),
    ).paint(canvas, size);
  }

  /// Length of the main cycle and the optional intro, for exports.
  @visibleForTesting
  static (Duration, Duration?) durationOf(
    NibAnimation animation, {
    NibExpression? expression,
  }) {
    final c = _clipFor(expression ?? animation);
    return (c.duration, c.intro);
  }

  @visibleForTesting
  static bool loopsByDefault(
    NibAnimation animation, {
    NibExpression? expression,
  }) => _clipFor(expression ?? animation).repeat;

  static _Clip _clipFor(NibMotion m) => switch (m) {
    NibAnimation a => _clips[a]!,
    NibExpression e => _faceClips[e]!,
  };

  static Rect _viewFor(NibExpression? expression, bool closeUp) =>
      expression != null && closeUp
      ? _NibPainter.closeUpView
      : _NibPainter.fullView;

  @override
  State<NibMascot> createState() => _NibMascotState();
}

class _NibMascotState extends State<NibMascot> with TickerProviderStateMixin {
  late final AnimationController _clip = AnimationController(vsync: this)
    ..addStatusListener(_onStatus);
  late final AnimationController _ambient = AnimationController(
    vsync: this,
    duration: _ambientPeriod,
  );
  late final AnimationController _blend = AnimationController(
    vsync: this,
    duration: _blendDuration,
    value: 1,
  );

  late _Request _req;
  bool _inIntro = false;
  bool _still = false;
  bool _started = false;
  int _cyclesDone = 0;
  Duration _elapsed = Duration.zero;

  /// Last frame drawn, and the frame a blend starts from.
  NibFrame? _last, _blendFrom;

  _Clip get _c => NibMascot._clipFor(_req.motion);
  bool get _loops => _req.repeat ?? _c.repeat;

  @override
  void initState() {
    super.initState();
    widget.controller?._attach(this);
    _req =
        widget.controller?._takePending() ??
        _Request(widget._motion, repeat: widget.repeat);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_started || still != _still) {
      _started = true;
      _still = still;
      _begin(blend: false);
    }
  }

  @override
  void didUpdateWidget(NibMascot old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller?._detach(this);
      widget.controller?._attach(this);
    }
    if (old._motion != widget._motion || old.repeat != widget.repeat) {
      _play(_Request(widget._motion, repeat: widget.repeat));
    }
  }

  /// Switch to a new request, blending from the current pose.
  void _play(_Request r) {
    final previous = _req;
    _req = r;
    previous.finish();
    _begin(blend: true);
  }

  void _begin({required bool blend}) {
    _clip.stop();
    _cyclesDone = 0;
    _elapsed = Duration.zero;
    final c = _c;
    if (blend && c.blendIn && _last != null && !_still) {
      _blendFrom = _last;
      _blend.forward(from: 0);
    } else {
      _blendFrom = null;
      _blend.value = 1;
    }
    if (_still) {
      _inIntro = false;
      _ambient.stop();
      final r = _req;
      if (!_loops || r.cycles != null || r.duration != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _req == r) _complete(r);
        });
      }
      return;
    }
    if (!_ambient.isAnimating) _ambient.repeat();
    _inIntro = c.intro != null;
    _clip.duration = _inIntro ? c.intro : c.duration;
    _clip.forward(from: 0);
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed) return;
    if (_inIntro) {
      _inIntro = false;
      _clip.duration = _c.duration;
      _clip.forward(from: 0);
      return;
    }
    final r = _req;
    if (_loops) {
      _cyclesDone++;
      _elapsed += _c.duration;
      final limit =
          (r.cycles != null && _cyclesDone >= r.cycles!) ||
          (r.duration != null && _elapsed >= r.duration!);
      if (limit && !r.done.isCompleted) {
        _complete(r);
        if (_req != r) return; // `then` took over
      }
      _clip.forward(from: 0);
      return;
    }
    _complete(
      r,
    ); // one-shot: hold the final pose (still breathing) unless `then` is set
  }

  void _complete(_Request r) {
    r.finish();
    if (_req != r) return;
    if (!_loops) widget.onComplete?.call();
    final next = r.then;
    if (next != null && _req == r) _play(_Request(next));
  }

  NibFrame _frame() {
    final c = _c;
    if (_still) return _last = c.frame(c.rest);
    var f = _inIntro ? c.introFrame!(_clip.value) : c.frame(_clip.value);
    if (c.ambient) f = _withAmbient(f, _ambient.value);
    final from = _blendFrom;
    if (from != null && _blend.value < 1) {
      f = _lerpFrame(from, f, Curves.easeInOut.transform(_blend.value));
    }
    return _last = f;
  }

  @override
  void dispose() {
    widget.controller?._detach(this);
    _req.finish();
    _clip.dispose();
    _ambient.dispose();
    _blend.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sticker =
        widget.sticker ?? Theme.of(context).brightness == Brightness.dark;
    final outline = sticker ? NibColors.paper : null;
    return Semantics(
      label: widget.semanticLabel,
      image: true,
      child: RepaintBoundary(
        child: SizedBox.square(
          dimension: widget.size,
          child: AnimatedBuilder(
            animation: Listenable.merge([_clip, _ambient, _blend]),
            builder: (context, _) => CustomPaint(
              painter: _NibPainter(
                _frame(),
                outline,
                NibMascot._viewFor(widget.expression, widget.closeUp),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
