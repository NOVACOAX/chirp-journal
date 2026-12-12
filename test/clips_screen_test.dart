import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/clips/clips_screen.dart';
import 'package:chirp_journal/services/clips.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

JournalModel clip(int day, String name) => JournalModel(
  id: 'c$day',
  timestamp: DateTime(2026, 12, day, 12),
  videos: [name],
  kind: clipKind,
);

void main() {
  final now = DateTime(2026, 12, 12, 18);
  final added = <DateTime>[];

  setUp(() {
    added.clear();
    appData.value.directory = '/media';
    clipEntriesList.clear();
  });

  Future<void> pump(WidgetTester tester, List<JournalModel> clips) async {
    clipEntriesList.value = clips;
    await tester.pumpWidget(
      MaterialApp(
        home: ClipsScreen(
          now: () => now,
          onAdd: (day) async {
            added.add(day);
            return false;
          },
          durationMs: (path) async => path.endsWith('three.mp4') ? 3000 : 1000,
          thumbnailFor: (path) async => null,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows thumbnail on days with clips and count line', (
    tester,
  ) async {
    await pump(tester, [clip(3, 'one.mp4'), clip(5, 'three.mp4')]);
    expect(find.byKey(const ValueKey('clip-2026-12-03')), findsOneWidget);
    expect(find.byKey(const ValueKey('clip-2026-12-05')), findsOneWidget);
    expect(find.byKey(const ValueKey('clip-2026-12-04')), findsNothing);
    expect(find.text('4 seconds this month'), findsOneWidget);
  });

  testWidgets('one clip says 1 second', (tester) async {
    await pump(tester, [clip(3, 'one.mp4')]);
    expect(find.text('1 second this month'), findsOneWidget);
  });

  testWidgets('future days are not tappable', (tester) async {
    await pump(tester, []);
    await tester.tap(find.byKey(const ValueKey('day-2026-12-20')));
    await tester.pump();
    expect(added, isEmpty);
  });

  testWidgets('tapping an empty past day opens the add sheet', (tester) async {
    await pump(tester, []);
    await tester.tap(find.byKey(const ValueKey('day-2026-12-08')));
    await tester.pump();
    expect(added, [DateTime(2026, 12, 8)]);
  });

  testWidgets('Today\'s second button opens the add sheet for today', (
    tester,
  ) async {
    await pump(tester, []);
    await tester.tap(find.text('Today\'s second'));
    await tester.pump();
    expect(added, [DateTime(2026, 12, 12)]);
  });
}
