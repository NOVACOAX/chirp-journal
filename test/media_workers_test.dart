import 'package:chirp_journal/screens/journal/journal_grid.dart';
import 'package:chirp_journal/screens/journal/media_carousel.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// The media carousel and grid stop listening to entry changes once gone:
/// a leaked listener would scan every entry on each save, forever.
void main() {
  int listeners() => entryRevision.subject.length ?? 0;

  Future<void> mountAndUnmount(WidgetTester tester, Widget media) async {
    await tester.pumpWidget(GetMaterialApp(home: Scaffold(body: media)));
    await tester.pump();
    await tester.pumpWidget(const GetMaterialApp(home: SizedBox()));
    await tester.pump();
  }

  testWidgets('the carousel leaves no listener behind', (tester) async {
    final before = listeners();
    await mountAndUnmount(tester, const JournalCarousel(journalId: 'none'));
    expect(listeners(), before);
  });

  testWidgets('the grid leaves no listener behind', (tester) async {
    final before = listeners();
    await mountAndUnmount(tester, const JournalGrid(entryId: 'none'));
    expect(listeners(), before);
  });
}
