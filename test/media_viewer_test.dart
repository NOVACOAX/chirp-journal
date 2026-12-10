import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/journal/journal_media_carousel.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/zoomable_media.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// Audio items render without files or plugins, so they stand in for photos
/// in swipe tests.
Map<String, dynamic> _audio(String name, String entryId) => {
  'type': MediaType.audio,
  'path': '/nowhere/$name',
  'entryId': entryId,
};

void main() {
  setUp(() {
    selectedEntryId.value = '';
    journalEntriesList.value = [
      JournalModel(id: 'a', timestamp: DateTime(2026, 12, 1)),
      JournalModel(id: 'b', timestamp: DateTime(2026, 12, 2)),
    ];
    allJournalEntries.value = [...journalEntriesList];
  });

  Future<void> show(
    WidgetTester tester, {
    int startAt = 0,
    bool showEntryButton = true,
  }) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => MediaCarousel(
                  mediaList: [_audio('1.m4a', 'a'), _audio('2.m4a', 'b')],
                  startAt: startAt,
                  showEntryButton: showEntryButton,
                ),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  PageController pages(WidgetTester tester) =>
      tester.widget<PageView>(find.byType(PageView)).controller!;

  testWidgets('starts on the item tapped', (tester) async {
    await show(tester, startAt: 1);
    expect(pages(tester).page, 1);
  });

  testWidgets('a swipe moves to the next item', (tester) async {
    await show(tester);
    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    expect(pages(tester).page, 1);
  });

  testWidgets('go to entry opens the entry on screen', (tester) async {
    await show(tester);
    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Go to entry'));
    await tester.pumpAndSettle();
    expect(selectedEntryId.value, 'b');
    expect(find.byType(MediaCarousel), findsNothing);
  });

  testWidgets('no entry button from inside the entry', (tester) async {
    await show(tester, showEntryButton: false);
    expect(find.byTooltip('Go to entry'), findsNothing);
  });

  testWidgets('no entry button once the entry is gone', (tester) async {
    journalEntriesList.clear();
    allJournalEntries.clear();
    await show(tester);
    expect(find.byTooltip('Go to entry'), findsNothing);
  });

  group('ZoomableMedia', () {
    testWidgets('double-tap zooms in and out, and says so', (tester) async {
      final changes = <bool>[];
      await tester.pumpWidget(
        MaterialApp(
          home: ZoomableMedia(
            onZoomChanged: changes.add,
            child: const SizedBox.expand(child: ColoredBox(color: Colors.red)),
          ),
        ),
      );
      final at = tester.getCenter(find.byType(ZoomableMedia));
      Matrix4 matrix() => tester
          .widget<InteractiveViewer>(find.byType(InteractiveViewer))
          .transformationController!
          .value;

      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(matrix().getMaxScaleOnAxis(), ZoomableMedia.doubleTapScale);
      expect(changes, [true]);

      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(matrix().getMaxScaleOnAxis(), 1);
      expect(changes, [true, false]);
    });
  });

  testWidgets('a zoomed photo stops the swipe to the next', (tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: MediaCarousel(
          mediaList: [
            const {
              'type': MediaType.image,
              'path': '/nowhere/1.jpg',
              'entryId': 'a',
            },
            _audio('2.m4a', 'b'),
          ],
        ),
      ),
    );
    await tester.pump();
    ScrollPhysics? physics() =>
        tester.widget<PageView>(find.byType(PageView)).physics;
    expect(physics(), isNull);

    final at = tester.getCenter(find.byType(ZoomableMedia));
    await tester.tapAt(at);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(at);
    await tester.pumpAndSettle();
    expect(physics(), isA<NeverScrollableScrollPhysics>());

    await tester.fling(find.byType(PageView), const Offset(-400, 0), 1000);
    await tester.pumpAndSettle();
    expect(tester.widget<PageView>(find.byType(PageView)).controller!.page, 0);
  });
}
