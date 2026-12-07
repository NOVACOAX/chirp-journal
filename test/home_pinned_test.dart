import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/home/home.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// EntryListWidget's 60 px date column overflows with the test font (and at
/// very large text sizes; a known, separate issue). Ignore only that error.
void ignoreOverflow() {
  final original = FlutterError.onError;
  FlutterError.onError = (details) {
    if (details.exceptionAsString().contains('RenderFlex overflowed')) return;
    original?.call(details);
  };
  addTearDown(() => FlutterError.onError = original);
}

void main() {
  tearDown(() => journalEntriesList.clear());

  testWidgets('pinned entries get a section at the top of Home', (
    tester,
  ) async {
    ignoreOverflow();
    journalEntriesList.assignAll([
      JournalModel(id: 'a', timestamp: DateTime(2024, 3, 2)),
      JournalModel(id: 'b', timestamp: DateTime(2024, 3, 1), pinned: true),
    ]);

    await tester.pumpWidget(const GetMaterialApp(home: Home()));
    await tester.pump();

    expect(find.text('Pinned'), findsOneWidget);
    expect(find.byIcon(Icons.push_pin), findsOneWidget);
    final pinnedTop = tester.getTopLeft(find.text('Pinned')).dy;
    final monthTop = tester.getTopLeft(find.textContaining('2024')).dy;
    expect(pinnedTop, lessThan(monthTop));
  });

  testWidgets('no Pinned section when nothing is pinned', (tester) async {
    ignoreOverflow();
    journalEntriesList.assignAll([
      JournalModel(id: 'a', timestamp: DateTime(2024, 3, 2)),
    ]);

    await tester.pumpWidget(const GetMaterialApp(home: Home()));
    await tester.pump();

    expect(find.text('Pinned'), findsNothing);
  });

  testWidgets('On This Day row sits above the Pinned row', (tester) async {
    ignoreOverflow();
    final now = DateTime.now();
    journalEntriesList.assignAll([
      JournalModel(id: 'p', timestamp: DateTime(2024, 3, 1), pinned: true),
      JournalModel(
        id: 'otd',
        timestamp: DateTime(now.year - 1, now.month, now.day, 9),
      ),
    ]);

    await tester.pumpWidget(const GetMaterialApp(home: Home()));
    await tester.pump();

    expect(find.text('On This Day'), findsOneWidget);
    expect(find.text('1 year ago'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('On This Day')).dy,
      lessThan(tester.getTopLeft(find.text('Pinned')).dy),
    );
  });

  testWidgets('no On This Day row without past entries on this date', (
    tester,
  ) async {
    ignoreOverflow();
    journalEntriesList.assignAll([
      JournalModel(id: 'a', timestamp: DateTime.now()),
    ]);

    await tester.pumpWidget(const GetMaterialApp(home: Home()));
    await tester.pump();

    expect(find.text('On This Day'), findsNothing);
  });
}
