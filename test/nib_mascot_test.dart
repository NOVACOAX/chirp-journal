import 'dart:io';
import 'dart:ui' as ui;

import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(
  Widget child, {
  Brightness brightness = Brightness.light,
  bool reduceMotion = false,
}) => MaterialApp(
  theme: ThemeData(brightness: brightness),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Center(child: child),
  ),
);

void main() {
  group('NibMascot', () {
    for (final a in NibAnimation.values) {
      testWidgets('${a.name} paints every part of its cycle', (tester) async {
        final (cycle, intro) = NibMascot.durationOf(a);
        await tester.pumpWidget(_host(NibMascot(animation: a, size: 200)));
        final total = (intro ?? Duration.zero) + cycle * 2;
        for (
          var e = Duration.zero;
          e < total;
          e += const Duration(milliseconds: 100)
        ) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(tester.takeException(), isNull);
        expect(find.byType(NibMascot), findsOneWidget);
      });
    }

    for (final e in NibExpression.values) {
      for (final closeUp in [false, true]) {
        testWidgets(
          'expression ${e.name}${closeUp ? ' (close-up)' : ''} loops cleanly',
          (tester) async {
            final (cycle, intro) = NibMascot.durationOf(
              NibAnimation.idle,
              expression: e,
            );
            var done = 0;
            await tester.pumpWidget(
              _host(
                NibMascot.expression(
                  e,
                  closeUp: closeUp,
                  size: 120,
                  onComplete: () => done++,
                ),
              ),
            );
            final total = (intro ?? Duration.zero) + cycle * 2;
            for (
              var t = Duration.zero;
              t < total;
              t += const Duration(milliseconds: 100)
            ) {
              await tester.pump(const Duration(milliseconds: 100));
            }
            expect(tester.takeException(), isNull);
            expect(done, 0, reason: 'expressions loop by default');
            expect(tester.hasRunningAnimations, isTrue);
          },
        );
      }
    }

    testWidgets('an expression can play once', (tester) async {
      var done = 0;
      await tester.pumpWidget(
        _host(
          NibMascot.expression(
            NibExpression.surprised,
            repeat: false,
            onComplete: () => done++,
          ),
        ),
      );
      for (var i = 0; i < 50; i++) {
        await tester.pump(
          const Duration(milliseconds: 100),
        ); // intro .5s + cycle 2.4s, then some
      }
      expect(done, 1);
    });

    testWidgets('switching between expressions and animations', (tester) async {
      await tester.pumpWidget(
        _host(const NibMascot.expression(NibExpression.sad)),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(
        _host(const NibMascot.expression(NibExpression.joyful)),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpWidget(
        _host(const NibMascot(animation: NibAnimation.hello)),
      );
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('one-shot animations call onComplete once', (tester) async {
      for (final a in NibAnimation.values.where(
        (a) => !NibMascot.loopsByDefault(a),
      )) {
        var done = 0;
        await tester.pumpWidget(
          _host(
            NibMascot(key: ValueKey(a), animation: a, onComplete: () => done++),
          ),
        );
        final (cycle, intro) = NibMascot.durationOf(a);
        await tester.pump(
          cycle + (intro ?? Duration.zero) + const Duration(milliseconds: 50),
        );
        await tester.pump(cycle * 2);
        expect(done, 1, reason: a.name);
      }
    });

    testWidgets('looping animations keep going', (tester) async {
      var done = 0;
      await tester.pumpWidget(
        _host(
          NibMascot(animation: NibAnimation.flying, onComplete: () => done++),
        ),
      );
      await tester.pump(const Duration(seconds: 5));
      expect(done, 0);
      expect(tester.hasRunningAnimations, isTrue);
    });

    testWidgets('reduced motion shows a still frame and still completes', (
      tester,
    ) async {
      var done = 0;
      await tester.pumpWidget(
        _host(
          NibMascot(animation: NibAnimation.saved, onComplete: () => done++),
          reduceMotion: true,
        ),
      );
      await tester.pump();
      expect(done, 1);
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('switching animation restarts cleanly', (tester) async {
      await tester.pumpWidget(
        _host(const NibMascot(animation: NibAnimation.peek)),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpWidget(
        _host(const NibMascot(animation: NibAnimation.celebrate)),
      );
      await tester.pump(const Duration(seconds: 3));
      expect(tester.takeException(), isNull);
    });

    testWidgets('dark theme renders with the sticker outline', (tester) async {
      await tester.pumpWidget(
        _host(const NibMascot(), brightness: Brightness.dark),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
    });
  });

  group('NibController transitions', () {
    Future<void> run(WidgetTester tester, Duration d) async {
      for (
        var t = Duration.zero;
        t < d;
        t += const Duration(milliseconds: 50)
      ) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    const celebrate = Duration(milliseconds: 2200),
        idle = Duration(milliseconds: 6000);

    testWidgets('react: idle → celebrate → back to idle', (tester) async {
      final nib = NibController();
      await tester.pumpWidget(_host(NibMascot(controller: nib)));
      await run(tester, const Duration(seconds: 1));
      var done = false;
      nib.react(NibAnimation.celebrate).then((_) => done = true);
      expect(nib.current, NibAnimation.celebrate);
      await run(tester, celebrate + const Duration(milliseconds: 200));
      expect(done, isTrue);
      expect(nib.current, NibAnimation.idle);
      expect(tester.takeException(), isNull);
    });

    testWidgets('await chain: celebrate, then one idle cycle, then happy', (
      tester,
    ) async {
      final nib = NibController();
      await tester.pumpWidget(_host(NibMascot(controller: nib)));
      final log = <String>[];
      () async {
        await nib.play(NibAnimation.celebrate);
        log.add('celebrated');
        await nib.play(NibAnimation.idle, cycles: 1);
        log.add('idled');
        nib.play(NibExpression.happy);
      }();
      await run(tester, const Duration(seconds: 1));
      expect(nib.current, NibAnimation.celebrate);
      await run(tester, celebrate);
      expect(log, ['celebrated']);
      expect(nib.current, NibAnimation.idle);
      await run(tester, idle);
      expect(log, ['celebrated', 'idled']);
      expect(nib.current, NibExpression.happy);
      await run(tester, const Duration(seconds: 5));
      expect(
        nib.current,
        NibExpression.happy,
        reason: 'the last motion keeps looping',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('sequence() does the same in one call', (tester) async {
      final nib = NibController();
      await tester.pumpWidget(_host(NibMascot(controller: nib)));
      nib.sequence([
        NibAnimation.celebrate,
        NibAnimation.idle,
        NibExpression.happy,
      ]);
      await run(tester, celebrate + idle + const Duration(milliseconds: 500));
      expect(nib.current, NibExpression.happy);
    });

    testWidgets('then: chains automatically', (tester) async {
      final nib = NibController();
      await tester.pumpWidget(_host(NibMascot(controller: nib)));
      nib.play(NibAnimation.saved, then: NibExpression.proud);
      await run(tester, const Duration(milliseconds: 1800));
      expect(nib.current, NibExpression.proud);
    });

    testWidgets('playing something else interrupts a sequence', (tester) async {
      final nib = NibController();
      await tester.pumpWidget(_host(NibMascot(controller: nib)));
      var seqDone = false;
      nib
          .sequence([
            NibAnimation.celebrate,
            NibAnimation.idle,
            NibExpression.happy,
          ])
          .then((_) => seqDone = true);
      await run(tester, const Duration(milliseconds: 500));
      nib.play(NibExpression.sad);
      await run(tester, celebrate + idle + const Duration(seconds: 1));
      expect(seqDone, isTrue);
      expect(nib.current, NibExpression.sad);
    });

    testWidgets('a looping play completes only when interrupted', (
      tester,
    ) async {
      final nib = NibController();
      await tester.pumpWidget(_host(NibMascot(controller: nib)));
      var done = false;
      nib.play(NibAnimation.flying).then((_) => done = true);
      await run(tester, const Duration(seconds: 3));
      expect(done, isFalse);
      nib.play(NibAnimation.idle);
      await tester.pump();
      expect(done, isTrue);
    });

    testWidgets('switching every few frames never breaks the blend', (
      tester,
    ) async {
      final nib = NibController();
      await tester.pumpWidget(_host(NibMascot(controller: nib)));
      final motions = <NibMotion>[
        ...NibAnimation.values,
        ...NibExpression.values,
      ];
      for (var i = 0; i < motions.length * 2; i++) {
        nib.play(motions[(i * 7) % motions.length]);
        await run(tester, Duration(milliseconds: 100 + (i % 4) * 150));
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('changing the widget prop also blends', (tester) async {
      await tester.pumpWidget(_host(const NibMascot()));
      await run(tester, const Duration(seconds: 1));
      await tester.pumpWidget(
        _host(const NibMascot.expression(NibExpression.surprised)),
      );
      await run(tester, const Duration(seconds: 1));
      await tester.pumpWidget(
        _host(const NibMascot(animation: NibAnimation.peek)),
      );
      await run(tester, const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    });

    testWidgets('play before the widget is built starts with that motion', (
      tester,
    ) async {
      final nib = NibController();
      nib.play(NibExpression.wink);
      await tester.pumpWidget(_host(NibMascot(controller: nib)));
      expect(nib.current, NibExpression.wink);
    });

    testWidgets('reduced motion: sequences still reach the end', (
      tester,
    ) async {
      final nib = NibController();
      await tester.pumpWidget(
        _host(NibMascot(controller: nib), reduceMotion: true),
      );
      nib.sequence([
        NibAnimation.celebrate,
        NibAnimation.idle,
        NibExpression.happy,
      ]);
      for (var i = 0; i < 6; i++) {
        await tester.pump();
      }
      expect(nib.current, NibExpression.happy);
    });
  });

  // Frame export for the preview GIFs (mascot/src/export_gifs.py).
  // Runs only when NIB_FRAMES_DIR is set:
  //   NIB_FRAMES_DIR=/tmp/nib flutter test test/nib_mascot_test.dart --name export
  final out = Platform.environment['NIB_FRAMES_DIR'];
  testWidgets('export frames', (tester) async {
    const fps = 25, size = 240.0;
    final key = GlobalKey();
    Future<void> shot(
      Widget w,
      String path, {
      Color bg = const Color(0xFFF6F1E7),
    }) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: ColoredBox(color: bg, child: w),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File(path)
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }

    final jobs = <(String, NibAnimation, NibExpression?, bool)>[
      for (final a in NibAnimation.values) (a.name, a, null, false),
      for (final e in NibExpression.values)
        ('face-${e.name}', NibAnimation.idle, e, false),
      for (final e in NibExpression.values)
        ('_closeup/${e.name}', NibAnimation.idle, e, true),
    ];
    for (final (name, a, e, closeUp) in jobs) {
      final (cycle, intro) = NibMascot.durationOf(a, expression: e);
      final loops = NibMascot.loopsByDefault(a, expression: e);
      if (closeUp) {
        // one still per close-up, for review
        await shot(
          NibMascot.frameAt(a, .5, expression: e, closeUp: true, size: 120),
          '$out/$name.png',
        );
        continue;
      }
      final frames = <(double, bool)>[];
      if (intro != null) {
        final n = (intro.inMilliseconds * fps / 1000).round();
        for (var i = 0; i < n; i++) {
          frames.add((i / n, true));
        }
      }
      final n = (cycle.inMilliseconds * fps / 1000).round();
      for (var i = 0; i < n; i++) {
        frames.add((loops ? i / n : i / (n - 1), false));
      }
      if (!loops) {
        for (var i = 0; i < fps; i++) {
          frames.add((1, false)); // hold the settled pose for a second
        }
      }
      // breathe/blink: whole ambient cycles across the preview so it loops cleanly
      final ambientCycles = (frames.length / fps / 3).round().clamp(1, 99);
      for (var i = 0; i < frames.length; i++) {
        final (t, isIntro) = frames[i];
        final ambient = (i / frames.length * ambientCycles) % 1;
        await shot(
          NibMascot.frameAt(
            a,
            t,
            expression: e,
            intro: isIntro,
            ambient: ambient,
            size: size,
          ),
          '$out/$name/${i.toString().padLeft(4, '0')}.png',
        );
      }
      await shot(
        NibMascot.frameAt(
          a,
          .3,
          expression: e,
          ambient: .5,
          sticker: true,
          size: size,
        ),
        '$out/_sticker/$name.png',
        bg: const Color(0xFF252813),
      );
    }

    // Transition demo, recorded from the live widget: idle → react(celebrate)
    // → back to idle → happy. Shows the blends between motions.
    final nib = NibController();
    final live = MaterialApp(
      home: Center(
        child: RepaintBoundary(
          key: key,
          child: ColoredBox(
            color: const Color(0xFFF6F1E7),
            child: NibMascot(controller: nib, size: size),
          ),
        ),
      ),
    );
    await tester.pumpWidget(live);
    const step = Duration(milliseconds: 1000 ~/ fps);
    final script = <int, void Function()>{
      30: () => nib.react(NibAnimation.celebrate),
      30 + 55 + 40: () => nib.play(NibExpression.happy),
    };
    for (var i = 0; i < 30 + 55 + 40 + 62; i++) {
      script[i]?.call();
      await tester.pump(step);
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        File('$out/transition-demo/${i.toString().padLeft(4, '0')}.png')
          ..createSync(recursive: true)
          ..writeAsBytesSync(bytes!.buffer.asUint8List());
      });
    }
  }, skip: out == null);
}
