// Nib the magpie. Licensed under CC BY-NC-SA 4.0, not the GPL: no
// commercial use. See NOTICE.md.

part of '../nib_mascot.dart';

// Animated versions of the 12 facial expressions (mascot/svg/expressions),
// full body: wings and tail join in the body language. `closeUp` crops to the head.

final Map<NibExpression, _Clip> _faceClips = {
  NibExpression.happy: const _Clip(
    duration: Duration(milliseconds: 2400),
    frame: _happy,
  ),
  NibExpression.joyful: const _Clip(
    duration: Duration(milliseconds: 1200),
    frame: _joyful,
  ),
  NibExpression.curious: const _Clip(
    duration: Duration(milliseconds: 2800),
    frame: _curious,
    intro: Duration(milliseconds: 600),
    introFrame: _curiousIntro,
  ),
  NibExpression.surprised: const _Clip(
    duration: Duration(milliseconds: 2400),
    frame: _surprised,
    intro: Duration(milliseconds: 500),
    introFrame: _surprisedIntro,
  ),
  NibExpression.starstruck: const _Clip(
    duration: Duration(milliseconds: 1600),
    frame: _starstruck,
  ),
  NibExpression.love: const _Clip(
    duration: Duration(milliseconds: 1400),
    frame: _inLove,
  ),
  NibExpression.wink: const _Clip(
    duration: Duration(milliseconds: 2400),
    frame: _wink,
    rest: .5,
  ),
  NibExpression.proud: const _Clip(
    duration: Duration(milliseconds: 3000),
    frame: _proud,
  ),
  NibExpression.shy: const _Clip(
    duration: Duration(milliseconds: 3200),
    frame: _shy,
  ),
  NibExpression.sleepy: const _Clip(
    duration: Duration(milliseconds: 4400),
    frame: _sleepy,
    ambient: false,
    rest: .4,
  ),
  NibExpression.sad: const _Clip(
    duration: Duration(milliseconds: 3600),
    frame: _sad,
    rest: .5,
  ),
  NibExpression.determined: const _Clip(
    duration: Duration(milliseconds: 2000),
    frame: _determined,
  ),
};

NibFrame _expr({
  NibEyes eyes = NibEyes.open,
  NibEyes? rightEyes,
  Offset look = Offset.zero,
  Offset? rightLook,
  (double, double)? lid,
  double blink = 0,
  double eyeScale = 1,
  double beakOpen = 0,
  bool beakO = false,
  NibCheeks cheeks = NibCheeks.soft,
  double tilt = 0,
  Offset shift = Offset.zero,
  double squash = 1,
  double tuft = 0,
  double wingL = 0,
  double wingR = 0,
  double tail = 0,
  List<NibLayer> fx = const [],
}) => NibFrame(
  eyes: eyes,
  rightEyes: rightEyes,
  look: look,
  rightLook: rightLook,
  lid: lid,
  blink: blink,
  eyeScale: eyeScale,
  beakOpen: beakOpen,
  beakO: beakO,
  cheeks: cheeks,
  tilt: tilt,
  shift: shift,
  squash: squash,
  tuft: tuft,
  wingL: wingL,
  wingR: wingR,
  tail: tail,
  fx: fx,
);

/// Cheerful: bops side to side on the beat, little bounces and wing flaps,
/// tail wags, and a squint-smile with a chirp every bar. (Idle is the neutral one.)
NibFrame _happy(double t) {
  final beat = _wave(t, 2).abs();
  final smile = t > .55 && t < .8;
  return _expr(
    eyes: smile ? NibEyes.happy : NibEyes.open,
    look: Offset(.25 * _wave(t), .05),
    beakOpen: .6 * _pulse(t, .57, .78),
    cheeks: smile ? NibCheeks.blush : NibCheeks.soft,
    tilt: 5 * _wave(t),
    shift: Offset(0, -6 * beat),
    squash: 1 + .03 * beat,
    tuft: 6 * _wave(t, 2, .15),
    wingL: 10 + 10 * beat,
    wingR: 10 + 10 * beat,
    tail: 8 * _wave(t, 2),
  );
}

/// Giggling: squinty eyes, chirping beak, little bounces.
NibFrame _joyful(double t) {
  final hop = _wave(t, 2).abs();
  return _expr(
    eyes: NibEyes.happy,
    cheeks: NibCheeks.blush,
    beakOpen: .25 + .75 * hop,
    shift: Offset(0, -6 * hop),
    squash: 1 + .025 * hop,
    tilt: 3 * _wave(t),
    tuft: 6 * _wave(t, 2),
    wingL: 22 + 16 * hop,
    wingR: 22 + 16 * hop,
    tail: 6 * hop,
  );
}

void _curiousMark(Canvas c, double t, double pop) =>
    _question(c, 392, 100 + 4 * _wave(t), 1.2 * pop, rot: 8 * _wave(t, 1, .25));

/// Tilts the head in, one eye goes wide, a question mark pops up.
NibFrame _curiousIntro(double t) {
  final k = _ease(t);
  return _expr(
    look: Offset.lerp(Offset.zero, const Offset(.5, -.4), k)!,
    rightEyes: t > .35 ? NibEyes.wide : NibEyes.open,
    rightLook: Offset.lerp(Offset.zero, const Offset(.4, -.2), k)!,
    beakOpen: .35 * k,
    tilt: -9 * k,
    wingL: 8 * k,
    wingR: -20 * k,
    tail: 6 * k,
    fx: [
      (c) => _curiousMark(c, 0, Curves.easeOutBack.transform(_seg(t, .3, 1))),
    ],
  );
}

NibFrame _curious(double t) {
  final dart = _kf(t, const [
    (0, 0),
    (.3, 0),
    (.36, 1),
    (.6, 1),
    (.66, 0),
    (1, 0),
  ]);
  return _expr(
    look: Offset.lerp(const Offset(.5, -.4), const Offset(-.2, -.5), dart)!,
    rightEyes: NibEyes.wide,
    rightLook: Offset.lerp(
      const Offset(.4, -.2),
      const Offset(-.3, -.3),
      dart,
    )!,
    beakOpen: .35,
    tilt: -9 + 2 * _wave(t),
    tuft: 3 * _wave(t, 2),
    wingL: 8,
    wingR: -20 + 3 * _wave(t, 2),
    tail: 6 + 3 * _wave(t),
    fx: [(c) => _curiousMark(c, t, 1)],
  );
}

void _surpriseMarks(Canvas c, double t, double pop) {
  _bang(c, 398, 100, 1.1 * pop, rot: 8 * _wave(t, 3));
  _bang(c, 114, 112, .8 * pop, rot: -8 * _wave(t, 3, .3));
}

/// Jolts upright: eyes go wide, beak drops open, crest stands up.
NibFrame _surprisedIntro(double t) => _expr(
  eyes: t > .15 ? NibEyes.wide : NibEyes.open,
  beakO: t > .1,
  shift: Offset(0, _kf(t, const [(0, 0), (.15, -18), (.5, 0), (1, 0)])),
  squash: _kf(t, const [(0, 1), (.12, 1.08), (.3, .96), (.5, 1), (1, 1)]),
  tuft: -15 * _ease(_seg(t, 0, .3)),
  wingL: 55 * Curves.easeOutBack.transform(_seg(t, .05, .4)),
  wingR: 55 * Curves.easeOutBack.transform(_seg(t, .05, .4)),
  tail: 12 * _ease(_seg(t, 0, .3)),
  fx: [
    (c) => _surpriseMarks(c, 0, Curves.easeOutBack.transform(_seg(t, .15, .8))),
  ],
);

NibFrame _surprised(double t) => _expr(
  eyes: NibEyes.wide,
  beakO: true,
  tuft: -15 + 3 * _wave(t, 4),
  wingL: 55 + 4 * _wave(t, 2),
  wingR: 55 + 4 * _wave(t, 2, .5),
  tail: 12,
  fx: [(c) => _surpriseMarks(c, t, 1)],
);

/// Star eyes pulse, sparkles twinkle.
NibFrame _starstruck(double t) {
  double tw(double ph) => _pulse(_frac(t + ph), 0, .6);
  return _expr(
    eyes: NibEyes.star,
    eyeScale: 1 + .1 * _wave(t, 2).abs(),
    beakOpen: .9,
    tilt: 2 * _wave(t),
    tuft: 4 * _wave(t, 2),
    wingL: 32 + 12 * _wave(t, 4),
    wingR: 32 + 12 * _wave(t, 4, .5),
    tail: 5 * _wave(t, 2),
    fx: [
      (c) => _sparkle(c, 396, 96, 16 * tw(0), rot: 90 * t),
      (c) => _sparkle(c, 116, 120, 11 * tw(.33), rot: -90 * t),
      (c) => _sparkle(c, 384, 186, 9 * tw(.66)),
    ],
  );
}

/// Heart eyes beat, little hearts float up.
NibFrame _inLove(double t) {
  final beat = 1 + .15 * _pulse(t, 0, .14) + .08 * _pulse(t, .2, .32);
  return _expr(
    eyes: NibEyes.heart,
    eyeScale: beat,
    cheeks: NibCheeks.blush,
    beakOpen: .3,
    tilt: 3 * _wave(t),
    wingL: -24 - 4 * beat,
    wingR: -24 - 4 * beat,
    tail: 4 * _wave(t),
    fx: [
      (c) {
        for (final (ph, x, y, s) in const [
          (0.0, 392.0, 110.0, 1.5),
          (.5, 122.0, 126.0, 1.0),
        ]) {
          final p = _frac(t + ph);
          c.drawPath(
            _heart(x + 6 * _wave(p), y - 60 * p, s * (1 - .3 * p)),
            _fill(NibColors.rose, math.sin(math.pi * p)),
          );
        }
      },
    ],
  );
}

/// Looks at you, winks with a chirp, back to normal.
NibFrame _wink(double t) {
  final winking = t > .35 && t < .7;
  return _expr(
    eyes: winking ? NibEyes.happy : NibEyes.open,
    rightEyes: NibEyes.open,
    beakOpen: winking ? .9 : 0,
    tilt: 4 * _pulse(t, .3, .75),
    tuft: 8 * _pulse(t, .33, .55),
    wingR: 70 * _pulse(t, .32, .74),
    tail: 6 * _pulse(t, .32, .74),
    fx: [(c) => _sparkle(c, 158, 150, 13 * _pulse(t, .36, .7), rot: 180 * t)],
  );
}

/// Chin up, eyes closed, a self-satisfied puff.
NibFrame _proud(double t) => _expr(
  eyes: NibEyes.happy,
  cheeks: NibCheeks.blush,
  tilt: 6 + 2 * _wave(t),
  squash: 1 + .04 * _pulse(t, .1, .35),
  tuft: 4 * _wave(t, 2),
  wingL: 30,
  wingR: 30,
  tail: 8 + 3 * _wave(t),
  fx: [
    (c) =>
        _sparkle(c, 392, 104, 14 * (.4 + .6 * _wave(t, 2).abs()), rot: 60 * t),
  ],
);

/// Looks down and away, sneaks a glance up at you, looks away again.
NibFrame _shy(double t) {
  final peek = _kf(t, const [
    (0, 0),
    (.45, 0),
    (.52, 1),
    (.62, 1),
    (.68, 0),
    (1, 0),
  ]);
  return _expr(
    look: Offset.lerp(const Offset(-.5, .6), const Offset(.1, -.05), peek)!,
    cheeks: NibCheeks.blush,
    tilt: -7 + 2 * _wave(t) + 4 * peek,
    squash: .985,
    wingL: -20,
    wingR: -20 + 6 * peek,
    tail: -6 + 2 * _wave(t),
  );
}

/// Eyelids droop, head nods… jerks awake… droops again.
NibFrame _sleepy(double t) {
  final drift = _kf(t, const [(0, 0), (.55, 1), (.6, 0), (1, 0)]);
  final lid = _lerp(-8, 30, drift * drift);
  final breathe = _wave(t, 2);
  return _expr(
    look: const Offset(0, .4),
    lid: (lid, lid),
    tilt: -10 * drift,
    squash: 1 - .05 * drift + .02 * breathe,
    wingL: 10 * drift,
    wingR: 10 * drift,
    tail: -8 * drift,
    tuft: -12 * drift + 10 * _pulse(t, .56, .7),
    beakOpen: .2 * _pulse(t, .58, .7),
    fx: [
      (c) {
        for (var i = 0; i < 2; i++) {
          final p = _frac(t * 2 + i / 2);
          _letterZ(
            c,
            338 + 24 * p,
            120 - 56 * p,
            16 + 10 * p,
            math.sin(math.pi * p) * drift,
          );
        }
      },
    ],
  );
}

/// Sad eyes, a tear wells up and rolls down.
NibFrame _sad(double t) {
  final grow = _ease(_seg(t, 0, .3));
  final roll = _seg(t, .3, .85);
  final tearY = 246 + 70 * Curves.easeIn.transform(roll);
  return _expr(
    look: const Offset(0, .5),
    lid: (2, -26),
    cheeks: NibCheeks.none,
    tilt: -3,
    squash: .98 - .025 * _pulse(t, .86, .96),
    tuft: -8,
    wingL: 6,
    wingR: 6,
    tail: -10,
    fx: [(c) => _drop(c, 196, tearY, .9 * grow, 1 - _seg(t, .8, .95))],
  );
}

/// Narrowed eyes, two firm nods, crest up.
NibFrame _determined(double t) {
  final nod = _pulse(t, .05, .2) + _pulse(t, .25, .4);
  return _expr(
    look: const Offset(0, .1),
    lid: (-28, -4),
    squash: 1 - .04 * nod + .03 * _pulse(t, .6, .8),
    tuft: -10 - 4 * nod,
    wingL: 18 + 4 * nod,
    wingR: 18 + 4 * nod,
    tail: 8,
  );
}
