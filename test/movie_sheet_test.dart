import 'dart:async';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/clips.dart';
import 'package:chirp_journal/services/movie_plan.dart';
import 'package:chirp_journal/widgets/clips/movie_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

JournalModel clip(DateTime day, String file) => JournalModel(
  id: file,
  timestamp: day.add(const Duration(hours: 9)),
  kind: clipKind,
  videos: [file],
);

void main() {
  final now = DateTime(2026, 12, 20);

  Future<void> pump(
    WidgetTester tester,
    List<JournalModel> clips, {
    Map<String, int> ms = const {},
    bool syncOn = false,
    Future<void> Function()? syncNow,
    Set<String>? files,
  }) async {
    final have = files ?? {for (final c in clips) '/m/${c.videos!.first}'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MovieSheet(
            now: now,
            sources: MovieSources(
              clips: () => clips,
              mediaDir: () => '/m',
              exists: have.contains,
              durationMs: (p) async => ms[p] ?? 1000,
              syncOn: () => syncOn,
              syncNow: syncNow ?? () async {},
              settled: (_) async {},
            ),
            onMake: (_, _) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('sheet shows clip count and length', (tester) async {
    await pump(tester, [
      for (var d = 1; d <= 12; d++) clip(DateTime(2026, 12, d), '$d.mp4'),
    ]);
    expect(find.text('12 clips · 14.5 seconds'), findsOneWidget);
  });

  testWidgets('sheet adds up mixed clip lengths', (tester) async {
    await pump(
      tester,
      [
        clip(DateTime(2026, 12, 1), 'a.mp4'),
        clip(DateTime(2026, 12, 2), 'b.mp4'),
      ],
      ms: {'/m/b.mp4': 3000},
    );
    expect(find.text('2 clips · 6.5 seconds'), findsOneWidget);
  });

  testWidgets('Make is disabled with no clips', (tester) async {
    await pump(tester, const []);
    final make = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Make movie'),
    );
    expect(make.onPressed, isNull);
    expect(find.text('No clips in these dates'), findsOneWidget);
  });

  testWidgets('shows fetching line while syncing', (tester) async {
    final sync = Completer<void>();
    final files = {'/m/a.mp4'};
    await tester.pumpWidget(const SizedBox());
    final clips = [
      clip(DateTime(2026, 12, 1), 'a.mp4'),
      clip(DateTime(2026, 12, 2), 'b.mp4'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MovieSheet(
            now: now,
            sources: MovieSources(
              clips: () => clips,
              mediaDir: () => '/m',
              exists: files.contains,
              durationMs: (_) async => 1000,
              syncOn: () => true,
              syncNow: () => sync.future,
              settled: (_) async {},
            ),
            onMake: (_, _) async {},
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Fetching 1 clip…'), findsOneWidget);
    sync.complete();
    await tester.pumpAndSettle();
    expect(find.text('Fetching 1 clip…'), findsNothing);
    expect(
      find.text('1 day skipped (video not on this phone yet)'),
      findsOneWidget,
    );
    expect(find.text('1 clip · 3.5 seconds'), findsOneWidget);
  });
}
