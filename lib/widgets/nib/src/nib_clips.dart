// Nib the magpie. Licensed under CC BY-NC-SA 4.0, not the GPL: no
// commercial use. See NOTICE.md.

part of '../nib_mascot.dart';

/// One animation: a function from progress `t` (0…1) to a [NibFrame].
class _Clip {
  const _Clip({
    required this.duration,
    required this.frame,
    this.repeat = true,
    this.ambient = true,
    this.intro,
    this.introFrame,
    this.rest = 0,
    this.blendIn = true,
  });

  final Duration duration;
  final NibFrame Function(double t) frame;

  /// Loops by default? (Callers can override with `NibMascot.repeat`.)
  final bool repeat;

  /// Layer breathing + blinking on top.
  final bool ambient;

  /// Optional one-time intro before the main loop (e.g. peek rising up).
  final Duration? intro;
  final NibFrame Function(double t)? introFrame;

  /// Progress shown when the platform asks for reduced motion.
  final double rest;

  /// Blend in from the previous motion (off when the intro is itself an entrance).
  final bool blendIn;
}

const Duration _ambientPeriod = Duration(milliseconds: 3000);

final Map<NibAnimation, _Clip> _clips = {
  NibAnimation.idle: const _Clip(
    duration: Duration(milliseconds: 6000),
    frame: _idle,
  ),
  NibAnimation.hello: const _Clip(
    duration: Duration(milliseconds: 2400),
    frame: _hello,
    repeat: false,
    rest: .5,
  ),
  NibAnimation.writing: const _Clip(
    duration: Duration(milliseconds: 3600),
    frame: _writing,
    rest: .7,
  ),
  NibAnimation.saved: const _Clip(
    duration: Duration(milliseconds: 1600),
    frame: _saved,
    repeat: false,
    rest: 1,
  ),
  NibAnimation.shiny: const _Clip(
    duration: Duration(milliseconds: 2800),
    frame: _shiny,
  ),
  NibAnimation.celebrate: const _Clip(
    duration: Duration(milliseconds: 2200),
    frame: _celebrate,
    repeat: false,
    rest: 1,
  ),
  NibAnimation.thinking: const _Clip(
    duration: Duration(milliseconds: 2400),
    frame: _thinking,
  ),
  NibAnimation.flying: const _Clip(
    duration: Duration(milliseconds: 800),
    frame: _flying,
    ambient: false,
  ),
  NibAnimation.love: const _Clip(
    duration: Duration(milliseconds: 1600),
    frame: _love,
  ),
  NibAnimation.sleeping: const _Clip(
    duration: Duration(milliseconds: 4000),
    frame: _sleeping,
    ambient: false,
  ),
  NibAnimation.oops: const _Clip(
    duration: Duration(milliseconds: 2400),
    frame: _oops,
    rest: .5,
  ),
  NibAnimation.peek: const _Clip(
    duration: Duration(milliseconds: 3200),
    frame: _peek,
    intro: Duration(milliseconds: 900),
    introFrame: _peekIntro,
    blendIn: false,
  ),
};

// ── timing helpers ──────────────────────────────────────────────────────────
double _seg(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);
double _ease(double t) => Curves.easeInOut.transform(t.clamp(0.0, 1.0));
double _lerp(double a, double b, double t) => a + (b - a) * t;
double _frac(double x) => x - x.floorToDouble();
double _wave(double t, [double cycles = 1, double phase = 0]) =>
    math.sin(2 * math.pi * (t * cycles + phase));
double _pulse(double t, double a, double b) =>
    (t <= a || t >= b) ? 0 : math.sin(math.pi * (t - a) / (b - a));

/// Piecewise keyframes `(time, value)`, eased between each pair.
double _kf(double t, List<(double, double)> keys) {
  if (t <= keys.first.$1) return keys.first.$2;
  for (var i = 1; i < keys.length; i++) {
    final (t1, v1) = keys[i];
    if (t <= t1) {
      final (t0, v0) = keys[i - 1];
      return _lerp(v0, v1, _ease(_seg(t, t0, t1)));
    }
  }
  return keys.last.$2;
}

double _blinkAt(double a, double at) {
  const w = .03;
  final d = (a - at).abs();
  return d >= w ? 0 : 1 - d / w;
}

/// Breathing + a blink every ambient cycle.
NibFrame _withAmbient(NibFrame f, double a) {
  final breathe = _wave(a);
  final eyesClosed = f.eyes == NibEyes.happy || f.eyes == NibEyes.sleep;
  return f.copyWith(
    squash: f.squash * (1 + .012 * breathe),
    shift: f.shift + Offset(0, -2.5 * breathe),
    blink: eyesClosed ? f.blink : math.max(f.blink, _blinkAt(a, .3)),
  );
}

// ── clips ───────────────────────────────────────────────────────────────────
NibFrame _idle(double t) {
  // centre → glance right → glance left → centre
  final lx =
      .45 * _ease(_seg(t, .30, .38)) -
      .85 * _ease(_seg(t, .55, .63)) +
      .4 * _ease(_seg(t, .80, .88));
  return NibFrame(
    look: Offset(lx, .05),
    tilt: lx * 3,
    tuft: 3 * _wave(t, 2),
    tail: 2 * _wave(t, 1, .25),
    wingL: 2 * _wave(t, 2),
    wingR: 2 * _wave(t, 2, .5),
  );
}

NibFrame _hello(double t) {
  final waving = _seg(t, .2, .78);
  final r =
      138 * _ease(_seg(t, 0, .2)) * (1 - _ease(_seg(t, .78, 1))) +
      (t > .2 && t < .78 ? 16 * math.sin(2 * math.pi * 2.5 * waving) : 0);
  final tip = _wingTip(true, r);
  final pop = _pulse(t, .22, .8);
  return NibFrame(
    look: const Offset(.1, 0),
    beakOpen: math.max(_pulse(t, .22, .42), _pulse(t, .48, .68)),
    wingR: r,
    shift: Offset(0, -10 * _pulse(t, 0, .2)),
    tilt: t > .2 && t < .78 ? 2.5 * math.sin(2 * math.pi * 2.5 * waving) : 0,
    tuft: 6 * _pulse(t, .05, .3),
    fx: [
      (c) => _sparkle(c, tip.dx + 44, tip.dy - 26, 14 * pop, rot: 90 * t),
      (c) => _sparkle(
        c,
        tip.dx + 66,
        tip.dy + 18,
        9 * _pulse(t, .32, .85),
        rot: -90 * t,
      ),
    ],
  );
}

NibFrame _writing(double t) {
  const book = Offset(256, 364);
  final line = math.min((t * 3).floor(), 2);
  final lt = t * 3 - line;
  final write = _seg(lt, .05, .80);
  final ink = [
    for (var i = 0; i < 3; i++) i < line ? 1.0 : (i == line ? write : 0.0),
  ];
  final metric = _scribbles[line].computeMetrics().first;
  Offset tipLocal;
  if (lt <= .80) {
    tipLocal = metric.getTangentForOffset(metric.length * write)!.position;
  } else {
    final end = metric.getTangentForOffset(metric.length)!.position;
    final nextMetric = _scribbles[(line + 1) % 3].computeMetrics().first;
    final next = nextMetric.getTangentForOffset(0)!.position;
    final k = _ease(_seg(lt, .80, 1));
    tipLocal =
        Offset.lerp(end, next, k)! + Offset(0, -12 * math.sin(math.pi * k));
  }
  final tip = book + tipLocal;
  final across = ((tip.dx - 272) / 64).clamp(0.0, 1.0);
  return NibFrame(
    look: Offset(-.15 + .45 * across, .8),
    wingL: -28,
    wingR: -18 + 6 * across,
    tilt: 1.5 * _wave(t, 3),
    tuft: 2 * _wave(t, 6),
    over: [
      (c) {
        _openBook(
          c,
          book.dx,
          book.dy,
          ink: ink,
          inkOpacity: 1 - _seg(t, .95, 1),
        );
        _grip(c, 162, 372, 70);
        _pen(c, tip);
        _grip(c, tip.dx + 42, tip.dy - 56, 118);
      },
    ],
  );
}

NibFrame _saved(double t) {
  final happy = t > .2;
  final dy = _kf(t, const [(0, 0), (.15, 4), (.40, -46), (.58, 0), (1, 0)]);
  final squash = _kf(t, const [
    (0, 1),
    (.14, .92),
    (.22, 1.06),
    (.40, 1),
    (.55, 1.03),
    (.62, .92),
    (.74, 1.03),
    (.84, 1),
    (1, 1),
  ]);
  final arms = -28 + 10 * _pulse(t, .15, .5);
  return NibFrame(
    eyes: happy ? NibEyes.happy : NibEyes.open,
    cheeks: happy ? NibCheeks.blush : NibCheeks.soft,
    beakOpen: _pulse(t, .2, .62),
    wingL: arms,
    wingR: arms,
    shift: Offset(0, dy),
    squash: squash,
    tuft: -10 * _pulse(t, .22, .55),
    over: [
      (c) {
        _notebook(c, 256, 334, rot: -6);
        _grip(c, 192, 344, 75);
        _grip(c, 318, 330, -75);
      },
    ],
    fx: [
      (c) => _sparkle(c, 410, 120, 15 * _pulse(t, .35, .98), rot: 120 * t),
      (c) => _sparkle(c, 100, 150, 10 * _pulse(t, .45, .99), rot: -120 * t),
      (c) => _sparkle(c, 440, 200, 8 * _pulse(t, .5, .9)),
    ],
  );
}

NibFrame _shiny(double t) {
  final wr = 150 + 6 * _wave(t, 2);
  final tip = _wingTip(true, wr);
  final coin = tip + Offset(6, -24 - 4 * _wave(t, 2, .25));
  double tw(double ph) => _pulse(_frac(t * 2 + ph), 0, .6);
  return NibFrame(
    eyes: NibEyes.star,
    eyeScale: 1 + .07 * (.5 + .5 * _wave(t, 4)),
    beakOpen: .85,
    wingR: wr,
    wingL: -10,
    tuft: 3 * _wave(t, 2),
    over: [
      (c) => _coin(c, coin.dx, coin.dy, 32, spin: math.cos(2 * math.pi * t)),
    ],
    fx: [
      (c) => _sparkle(c, coin.dx + 52, coin.dy - 40, 15 * tw(0), rot: 45 * t),
      (c) => _sparkle(c, coin.dx - 52, coin.dy - 46, 10 * tw(.35)),
      (c) => _sparkle(c, coin.dx + 46, coin.dy + 42, 8 * tw(.7)),
    ],
  );
}

class _Confetto {
  const _Confetto(this.angle, this.speed, this.color, this.spin, this.round);
  final double angle, speed, spin;
  final Color color;
  final bool round;
}

final List<_Confetto> _confetti = () {
  final r = math.Random(7);
  const colors = [
    NibColors.gold,
    NibColors.rose,
    NibColors.sheen,
    NibColors.olive,
    NibColors.cheek,
  ];
  return [
    for (var i = 0; i < 28; i++)
      _Confetto(
        _rad(-150 + 120 * r.nextDouble()),
        260 + 180 * r.nextDouble(),
        colors[i % colors.length],
        (r.nextDouble() - .5) * 14,
        i % 4 == 0,
      ),
  ];
}();

NibFrame _celebrate(double t) {
  final dy = _kf(t, const [(0, 0), (.1, 6), (.32, -64), (.52, 0), (1, 0)]);
  final squash = _kf(t, const [
    (0, 1),
    (.1, .9),
    (.16, 1.08),
    (.32, 1),
    (.48, 1.04),
    (.55, .9),
    (.66, 1.03),
    (.74, 1),
    (1, 1),
  ]);
  final flapPhase = _seg(t, .14, .6);
  final wings =
      132 * _ease(_seg(t, .06, .18)) +
      (t > .14 && t < .6 ? 18 * math.sin(2 * math.pi * 3 * flapPhase) : 0) +
      (t >= .6 ? 6 * math.sin(2 * math.pi * 2 * _seg(t, .6, 1)) : 0);
  final u = _seg(t, .18, 1) * 1.7; // seconds since the burst
  final fade = 1 - _seg(t, .8, 1);
  return NibFrame(
    eyes: t > .08 ? NibEyes.happy : NibEyes.open,
    cheeks: NibCheeks.blush,
    beakOpen: t > .08 ? .9 : 0,
    wingL: wings,
    wingR: wings,
    shift: Offset(0, dy),
    squash: squash,
    tuft: -12 * _pulse(t, .1, .45),
    tail: 6 * _pulse(t, .1, .5),
    backdrop: [
      if (t > .18 && fade > 0)
        (c) {
          for (final p in _confetti) {
            final x = 256 + math.cos(p.angle) * p.speed * u;
            final y = 210 + math.sin(p.angle) * p.speed * u + 300 * u * u;
            final paint = _fill(p.color, fade);
            if (p.round) {
              c.drawCircle(Offset(x, y), 8, paint);
            } else {
              c.save();
              _rotateAbout(c, p.spin * u * 60, x, y);
              c.drawRRect(
                RRect.fromRectAndRadius(
                  Rect.fromCenter(center: Offset(x, y), width: 22, height: 12),
                  const Radius.circular(3),
                ),
                paint,
              );
              c.restore();
            }
          }
        },
    ],
  );
}

NibFrame _thinking(double t) {
  final lx = .55 - .9 * _ease(_seg(t, .35, .5)) + .9 * _ease(_seg(t, .8, .95));
  const dots = [(372.0, 118.0, 9.0), (398.0, 84.0, 13.0), (432.0, 42.0, 18.0)];
  return NibFrame(
    look: Offset(lx, -.8),
    wingR: -78 + 6 * (_pulse(t, .05, .14) + _pulse(t, .18, .27)),
    wingScaleR: .78,
    tilt: -4 + 2 * _wave(t),
    tuft: 3 * _wave(t, 1, .2),
    fx: [
      (c) {
        for (var i = 0; i < dots.length; i++) {
          final (x, y, r) = dots[i];
          final k = .75 + .4 * _pulse(_frac(t - i * .18), 0, .45);
          c.drawCircle(Offset(x, y), r * k, _fill(NibColors.paper));
          c.drawCircle(Offset(x, y), r * k, _stroke(NibColors.ink, 5));
        }
      },
    ],
  );
}

NibFrame _flying(double t) {
  final flap = _wave(t);
  return NibFrame(
    look: const Offset(.7, -.1),
    beakOpen: .5,
    wingL: 112 + 34 * flap,
    wingR: 100 + 34 * flap,
    wingScaleL: 1.04,
    wingScaleR: 1.04,
    shift: Offset(-6, 6 - 9 * _wave(t, 1, .25)),
    tilt: 5 + 1.5 * _wave(t, 1, .1),
    tail: 5 * _wave(t, 1, .5),
    tuft: -6 * flap,
    feet: false,
    shadow: false,
    fx: [
      (c) {
        const ys = [210.0, 260.0, 310.0];
        for (var i = 0; i < 3; i++) {
          final p = _frac(t + i / 3);
          final x = 100 - 46 * p;
          final len = 40.0 + 20 * (i % 2);
          c.drawLine(
            Offset(x, ys[i]),
            Offset(x - len, ys[i]),
            _stroke(NibColors.olive, 8, .55 * math.sin(math.pi * p)),
          );
        }
      },
    ],
  );
}

NibFrame _love(double t) {
  final beat = 1 + .1 * _pulse(t, 0, .14) + .06 * _pulse(t, .2, .32);
  final spread = (beat - 1) * 40;
  return NibFrame(
    eyes: NibEyes.happy,
    cheeks: NibCheeks.blush,
    wingL: -28,
    wingR: -28,
    tilt: 3 * _wave(t),
    tuft: 2 * _wave(t, 2),
    over: [
      (c) {
        _bigHeart(c, 256, 352, 4.6 * beat);
        _grip(c, 194 - spread, 344, 70);
        _grip(c, 318 + spread, 344, -70);
      },
    ],
    fx: [
      (c) {
        for (final (ph, x, y, s) in const [
          (0.0, 404.0, 150.0, 1.4),
          (.5, 104.0, 176.0, 1.0),
        ]) {
          final p = _frac(t + ph);
          c.drawPath(
            _heart(x - 8 * p, y - 70 * p, s * (1 - .3 * p)),
            _fill(NibColors.rose, math.sin(math.pi * p)),
          );
        }
      },
    ],
  );
}

NibFrame _sleeping(double t) {
  return NibFrame(
    eyes: NibEyes.sleep,
    wingL: -26,
    wingR: -26,
    squash: 1 + .025 * _wave(t),
    shift: Offset(0, -2 * _wave(t)),
    tilt: -6 + 1.2 * _wave(t, 1, .1),
    tuft: -10 + 2 * _wave(t),
    over: [
      (c) {
        _notebook(c, 256, 368, s: .92);
        _grip(c, 198, 376, 75);
        _grip(c, 314, 376, -75);
      },
    ],
    fx: [
      (c) {
        for (var i = 0; i < 3; i++) {
          final p = _frac(t + i / 3);
          _letterZ(
            c,
            344 + 34 * p,
            150 - 84 * p,
            22 + 16 * p,
            math.sin(math.pi * p),
          );
        }
      },
    ],
  );
}

NibFrame _oops(double t) {
  final shake = _seg(t, .05, .4);
  final p = _seg(t, .3, .95);
  return NibFrame(
    look: const Offset(0, -.2),
    lid: (-6, -28),
    beakO: true,
    wingL: 62 + 10 * _pulse(t, 0, .2),
    wingR: 62 + 10 * _pulse(t, 0, .2),
    shift: Offset(
      t > .05 && t < .4
          ? 7 * math.sin(2 * math.pi * 6 * shake) * (1 - shake)
          : 0,
      0,
    ),
    fx: [(c) => _drop(c, 372, 118 + 52 * p, 1.4, math.sin(math.pi * p))],
  );
}

const Rect _peekClip = Rect.fromLTRB(-8, -8, 520, 392);

NibFrame _peekFrame({
  required double dy,
  required double lx,
  required double grips,
  required double t,
}) => NibFrame(
  look: Offset(lx, -.3),
  shift: Offset(0, dy),
  clip: _peekClip,
  feet: false,
  shadow: false,
  tailVisible: false,
  tuft: 3 * _wave(t, 2),
  foreground: [
    (c) {
      _ledge(c);
      _grip(c, 140, 386, 0, grips);
      _grip(c, 372, 386, 180, grips);
      _sparkle(c, 84, 300, 12 * grips * (.6 + .4 * _wave(t, 2).abs()));
      _sparkle(c, 440, 320, 8 * grips * (.6 + .4 * _wave(t, 2, .25).abs()));
    },
  ],
);

NibFrame _peekIntro(double t) => _peekFrame(
  dy: _lerp(340, 128, Curves.easeOutBack.transform(t)),
  lx: 0,
  grips: _ease(_seg(t, .55, .85)),
  t: t,
);

NibFrame _peek(double t) => _peekFrame(
  dy: 128,
  lx: _kf(t, const [
    (0, 0),
    (.12, -.6),
    (.35, -.6),
    (.47, .6),
    (.7, .6),
    (.82, 0),
    (1, 0),
  ]),
  grips: 1,
  t: t,
);
