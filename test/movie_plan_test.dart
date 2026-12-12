import 'dart:ui';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/clips.dart';
import 'package:chirp_journal/services/movie_plan.dart';
import 'package:flutter_test/flutter_test.dart';

JournalModel clip(DateTime day, String file) => JournalModel(
  id: file,
  timestamp: day.add(const Duration(hours: 9)),
  kind: clipKind,
  videos: [file],
);

void main() {
  test('movieDates lastMonth in January is December of last year', () {
    final r = movieDates(MovieRange.lastMonth, DateTime(2027, 1, 15));
    expect(r.from, DateTime(2026, 12, 1));
    expect(r.to, DateTime(2026, 12, 31));
  });

  test('movieDates thisMonth, thisYear and custom', () {
    final now = DateTime(2026, 2, 10, 14);
    expect(movieDates(MovieRange.thisMonth, now).from, DateTime(2026, 2, 1));
    expect(movieDates(MovieRange.thisMonth, now).to, DateTime(2026, 2, 28));
    expect(movieDates(MovieRange.thisYear, now).from, DateTime(2026, 1, 1));
    expect(movieDates(MovieRange.thisYear, now).to, DateTime(2026, 12, 31));
    final c = movieDates(
      MovieRange.custom,
      now,
      from: DateTime(2026, 1, 3, 8),
      to: DateTime(2026, 1, 9, 20),
    );
    expect(c.from, DateTime(2026, 1, 3));
    expect(c.to, DateTime(2026, 1, 9));
  });

  test('moviePlan orders by date', () {
    final plan = moviePlan(
      [
        clip(DateTime(2026, 12, 3), 'c.mp4'),
        clip(DateTime(2026, 12, 1), 'a.mp4'),
      ],
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 31),
      '/m',
      (_) => true,
      (_) => 1000,
    );
    expect(plan.clips.map((c) => c.path), ['/m/a.mp4', '/m/c.mp4']);
    expect(plan.clips.first.day, DateTime(2026, 12, 1));
    expect(plan.length, const Duration(milliseconds: 4500));
  });

  test('moviePlan skips clips without a file', () {
    final plan = moviePlan(
      [
        clip(DateTime(2026, 12, 1), 'a.mp4'),
        clip(DateTime(2026, 12, 2), 'b.mp4'),
        clip(DateTime(2026, 12, 3), 'c.mp4'),
      ],
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 31),
      '/m',
      (p) => p != '/m/b.mp4',
      (p) => p == '/m/c.mp4' ? 3000 : 1000,
    );
    expect(plan.missing, [DateTime(2026, 12, 2)]);
    expect(plan.clips, hasLength(2));
    expect(plan.length, const Duration(milliseconds: 6500));
  });

  group('planWithFetch', () {
    late Set<String> files;
    late int syncs;
    late bool syncOn;
    final fetching = <int>[];

    MovieSources sources() => MovieSources(
      clips: () => [
        clip(DateTime(2026, 12, 1), 'a.mp4'),
        clip(DateTime(2026, 12, 2), 'b.mp4'),
      ],
      mediaDir: () => '/m',
      exists: files.contains,
      durationMs: (_) async => 1000,
      syncOn: () => syncOn,
      syncNow: () async {
        syncs++;
        files.add('/m/b.mp4');
      },
      settled: (_) async {},
    );

    setUp(() {
      files = {'/m/a.mp4'};
      syncs = 0;
      syncOn = true;
      fetching.clear();
    });

    test('fetches missing clips before skipping', () async {
      final plan = await planWithFetch(
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 31),
        sources: sources(),
        onFetching: fetching.add,
      );
      expect(plan.missing, isEmpty);
      expect(plan.clips, hasLength(2));
      expect(syncs, 1);
      expect(fetching, [1]);
    });

    test('no sync when sync is off', () async {
      syncOn = false;
      final plan = await planWithFetch(
        DateTime(2026, 12, 1),
        DateTime(2026, 12, 31),
        sources: sources(),
        onFetching: fetching.add,
      );
      expect(plan.missing, [DateTime(2026, 12, 2)]);
      expect(syncs, 0);
      expect(fetching, isEmpty);
    });
  });

  test('clipGainDb', () {
    // * Ruling: the plan said peak -10 → +10, but that puts the peak at
    // * 0 dBFS, over the spec's -1 dBFS limit; peak -12 keeps the case.
    expect(clipGainDb(rmsDb: -30, peakDb: -12), 10);
    expect(clipGainDb(rmsDb: -30, peakDb: -10), 9);
    expect(clipGainDb(rmsDb: -8, peakDb: -1), -12);
    expect(clipGainDb(rmsDb: -40, peakDb: -4), 3);
    expect(clipGainDb(rmsDb: -10, peakDb: 0), -10);
    expect(clipGainDb(rmsDb: -60, peakDb: -40), 0);
    expect(clipGainDb(rmsDb: -45, peakDb: -30), 12);
    expect(clipGainDb(rmsDb: 5, peakDb: 6), -20);
  });

  test('movieShape sizes', () {
    expect(MovieShape.portrait.width, 1080);
    expect(MovieShape.portrait.height, 1920);
    expect(MovieShape.landscape.width, 1920);
  });

  test('fittedPicture keeps the aspect inside the frame', () {
    expect(
      fittedPicture(1920, 1080, 1080, 1920),
      const Rect.fromLTWH(0, 656.25, 1080, 607.5),
    );
    expect(
      fittedPicture(1080, 1920, 1080, 1920),
      const Rect.fromLTWH(0, 0, 1080, 1920),
    );
  });
}
