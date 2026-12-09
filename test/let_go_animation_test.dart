import 'dart:math';

import 'package:chirp_journal/services/nib_rhymes.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:chirp_journal/widgets/rant/let_go_animation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _rhyme =
    'Scrunched it up and let it fly.\nThat one\'s gone, so let it lie.';

Widget _host({required VoidCallback onDone, bool reduceMotion = false}) =>
    MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: Scaffold(
            body: LetGoAnimation(
              rhyme: _rhyme,
              onDone: onDone,
              page: const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Everything that went wrong today'),
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  group('Nib rhymes', () {
    test('there are six, each exactly two lines', () {
      expect(nibLetGoRhymes, hasLength(6));
      for (final r in nibLetGoRhymes) {
        final lines = r.split('\n');
        expect(lines, hasLength(2), reason: r);
        expect(lines.every((l) => l.trim().isNotEmpty), isTrue, reason: r);
      }
    });

    test('pickRhyme never repeats the last one', () {
      final random = Random(42);
      String? last;
      for (var i = 0; i < 200; i++) {
        final next = pickRhyme(last: last, random: random);
        expect(nibLetGoRhymes, contains(next));
        expect(next, isNot(last));
        last = next;
      }
    });

    test('pickRhyme reaches every rhyme', () {
      final random = Random(7);
      final seen = <String>{};
      String? last;
      for (var i = 0; i < 200; i++) {
        final next = pickRhyme(last: last, random: random);
        seen.add(next);
        last = next;
      }
      expect(seen, hasLength(nibLetGoRhymes.length));
    });
  });

  group('LetGoAnimation', () {
    testWidgets('crumples the page, then Nib says the rhyme; tap closes once', (
      tester,
    ) async {
      var done = 0;
      await tester.pumpWidget(_host(onDone: () => done++));

      // The page is there to be snapshotted; Nib is not yet.
      expect(find.text('Everything that went wrong today'), findsOneWidget);
      expect(find.byType(NibMascot), findsNothing);

      // Crumple and toss (~2.35 s), then Nib fades in. Nib loops, so
      // pumpAndSettle would never return: step through time instead.
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
      }
      expect(find.text('Everything that went wrong today'), findsNothing);
      expect(find.byType(NibMascot), findsOneWidget);
      expect(find.text(_rhyme), findsOneWidget);
      expect(done, 0);

      await tester.tap(find.byType(LetGoAnimation));
      await tester.tap(find.byType(LetGoAnimation));
      expect(done, 1);

      // The auto-close timer is cancelled, so nothing fires later.
      await tester.pump(const Duration(seconds: 4));
      expect(done, 1);
    });

    testWidgets('closes by itself after the rhyme has shown a while', (
      tester,
    ) async {
      var done = 0;
      await tester.pumpWidget(_host(onDone: () => done++));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(_rhyme), findsOneWidget);
      expect(done, 0);
      await tester.pump(const Duration(seconds: 3));
      expect(done, 1);
      await tester.pump(const Duration(seconds: 3));
      expect(done, 1);
    });

    testWidgets('a tap during the crumple skips ahead to Nib', (tester) async {
      var done = 0;
      await tester.pumpWidget(_host(onDone: () => done++));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byType(LetGoAnimation));
      await tester.pump();
      expect(done, 0);
      expect(find.byType(NibMascot), findsOneWidget);
      expect(find.text(_rhyme), findsOneWidget);
      await tester.pump(const Duration(seconds: 4));
      expect(done, 1);
    });

    testWidgets('with reduced motion, goes straight to Nib', (tester) async {
      var done = 0;
      await tester.pumpWidget(_host(onDone: () => done++, reduceMotion: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Everything that went wrong today'), findsNothing);
      expect(find.byType(NibMascot), findsOneWidget);
      expect(find.text(_rhyme), findsOneWidget);
      // Nib holds still under reduced motion, so this settles.
      await tester.pumpAndSettle();
      await tester.tap(find.byType(LetGoAnimation));
      expect(done, 1);
      await tester.pump(const Duration(seconds: 4));
      expect(done, 1);
    });

    testWidgets('picks a rhyme itself when none is given', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: LetGoAnimation(onDone: () {}, page: const SizedBox()),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
      final shown = nibLetGoRhymes.where(
        (r) => find.text(r).evaluate().isNotEmpty,
      );
      expect(shown, hasLength(1));
      await tester.pump(const Duration(seconds: 4));
    });
  });
}
