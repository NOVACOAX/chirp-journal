import 'dart:async';

import 'package:chirp_journal/services/image_sampling.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('thumbnailSampleSize', () {
    test('subsamples huge photos but keeps short side >= target', () {
      // 6144x8160 seen in the crash log: short side 6144 / 8 = 768 >= 400.
      expect(thumbnailSampleSize(6144, 8160, 400), 8);
      expect(thumbnailSampleSize(8160, 6144, 400), 8);
      expect(thumbnailSampleSize(4000, 5000, 400), 8); // 500 >= 400
      expect(thumbnailSampleSize(4000, 5000, 150), 16); // 250 >= 150
    });

    test('never subsamples images already near target', () {
      expect(thumbnailSampleSize(720, 1650, 400), 1);
      expect(thumbnailSampleSize(300, 300, 400), 1);
    });

    test('invalid dimensions fall back to a full decode', () {
      expect(thumbnailSampleSize(0, 100, 400), 1);
      expect(thumbnailSampleSize(100, 100, 0), 1);
    });
  });

  group('TaskQueue', () {
    test(
      'completes with the job result (regression: self-await hang)',
      () async {
        final queue = TaskQueue<int>(maxConcurrent: 1);
        final result = await queue
            .run('a', () async => 42)
            .timeout(const Duration(seconds: 2));
        expect(result, 42);
      },
    );

    test('shares the pending future for the same key', () async {
      final queue = TaskQueue<int>(maxConcurrent: 1);
      final gate = Completer<int>();
      var starts = 0;
      Future<int> start() {
        starts++;
        return gate.future;
      }

      final first = queue.run('a', start);
      final second = queue.run('a', start);
      expect(identical(first, second), isTrue);
      gate.complete(7);
      expect(await second.timeout(const Duration(seconds: 2)), 7);
      expect(starts, 1);
    });

    test('starts fresh after a job settles, including after failure', () async {
      final queue = TaskQueue<int>(maxConcurrent: 1);
      await expectLater(
        queue.run('a', () async => throw StateError('boom')),
        throwsStateError,
      );
      expect(await queue.run('a', () async => 1), 1);
    });

    test('never runs more than maxConcurrent jobs at once', () async {
      final queue = TaskQueue<int>(maxConcurrent: 2);
      final gates = List.generate(5, (_) => Completer<int>());
      var running = 0;
      var peak = 0;
      final results = [
        for (var i = 0; i < 5; i++)
          queue.run('$i', () async {
            running++;
            peak = running > peak ? running : peak;
            final value = await gates[i].future;
            running--;
            return value;
          }),
      ];
      await Future<void>.delayed(Duration.zero);
      expect(running, 2);
      for (var i = 0; i < 5; i++) {
        gates[i].complete(i);
        await Future<void>.delayed(Duration.zero);
      }
      expect(await Future.wait(results), [0, 1, 2, 3, 4]);
      expect(peak, 2);
    });

    test('urgent jobs, and urgent re-requests, jump the queue', () async {
      final queue = TaskQueue<String>(maxConcurrent: 1);
      final blocker = Completer<String>();
      final order = <String>[];
      Future<String> job(String key) async {
        order.add(key);
        return key;
      }

      final running = queue.run('blocker', () => blocker.future);
      final background = [
        for (final key in ['b1', 'b2', 'b3']) queue.run(key, () => job(key)),
      ];
      final visible = queue.run('v', () => job('v'), urgent: true);
      // * Already queued in the background, now on screen: promoted.
      final promoted = queue.run('b3', () => job('dup'), urgent: true);
      expect(identical(promoted, background[2]), isTrue);

      blocker.complete('blocker');
      await Future.wait([running, visible, ...background]);
      expect(order, ['b3', 'v', 'b1', 'b2']);
    });

    test('a job that throws synchronously still frees its slot', () async {
      final queue = TaskQueue<int>(maxConcurrent: 1);
      await expectLater(
        queue.run('a', () => throw StateError('sync boom')),
        throwsStateError,
      );
      expect(
        await queue.run('b', () async => 2).timeout(const Duration(seconds: 2)),
        2,
      );
    });
  });
}
