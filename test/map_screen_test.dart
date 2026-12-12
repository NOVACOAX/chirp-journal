import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/map/map_screen.dart';
import 'package:chirp_journal/screens/map/stack_sheet.dart';
import 'package:chirp_journal/services/places.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/drawers_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'support/fake_location.dart';

JournalModel _e(String id, {double? lat, double? lon, DateTime? at}) =>
    JournalModel(
      id: id,
      json: '[{"insert":"Entry $id\\n"}]',
      timestamp: at ?? DateTime(2026, 12, 1, 9),
      latitude: lat,
      longitude: lon,
    );

/// Nib loops on the empty state, so frames are pumped instead of settled.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late FakeLocationSource source;

  setUp(() {
    appData.value = AppData();
    allJournalEntries.clear();
    source = FakeLocationSource(accessResult: LocationAccess.denied);
    Places.instance = Places(source);
    Places.saveAppData = (data) async {
      appData.value = data;
      appData.refresh();
    };
  });
  tearDown(allJournalEntries.clear);

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: MapScreen(
          mapBuilder: (_, entries) =>
              Text('map with ${entries.length}', key: const Key('fake-map')),
        ),
      ),
    );
    await _settle(tester);
  }

  testWidgets('empty state when no entry has a place', (tester) async {
    allJournalEntries.add(_e('none'));
    await pump(tester);
    expect(find.byKey(const Key('fake-map')), findsNothing);
    expect(find.text('Turn on Save places'), findsOneWidget);
    expect(find.text('Find places from your photos'), findsOneWidget);
    expect(find.byKey(const Key('map-empty-nib')), findsOneWidget);
  });

  testWidgets('"Turn on Save places" turns it on and then hides', (
    tester,
  ) async {
    source.requestResult = LocationAccess.granted;
    await pump(tester);
    await tester.tap(find.text('Turn on Save places'));
    await _settle(tester);
    expect(appData.value.saveLocation, isTrue);
    expect(find.text('Turn on Save places'), findsNothing);
  });

  testWidgets('"Turn on Save places" hides when it is already on', (
    tester,
  ) async {
    appData.value.saveLocation = true;
    source.accessResult = LocationAccess.granted;
    await pump(tester);
    expect(find.text('Turn on Save places'), findsNothing);
    expect(find.text('Find places from your photos'), findsOneWidget);
  });

  testWidgets('shows the map with only mappable entries', (tester) async {
    allJournalEntries.addAll([
      _e('a', lat: -1.26, lon: 36.8),
      _e('b', lat: 51.5, lon: -0.12),
      _e('none'),
      _e('private', lat: 1, lon: 1)..privacyLevel = 1,
    ]);
    await pump(tester);
    expect(find.text('map with 2'), findsOneWidget);
  });

  testWidgets('the app bar menu offers "Find places from your photos"', (
    tester,
  ) async {
    allJournalEntries.add(_e('a', lat: -1.26, lon: 36.8));
    await pump(tester);
    await tester.tap(find.byTooltip('More'));
    await _settle(tester);
    expect(find.text('Find places from your photos'), findsOneWidget);
  });

  testWidgets('drawer has a Map item that opens /map', (tester) async {
    String? opened;
    await tester.pumpWidget(
      GetMaterialApp(
        initialRoute: '/',
        getPages: [
          GetPage(
            name: '/',
            page: () => Scaffold(
              drawer: AppDrawers().mainDrawer(SearchController()),
              body: Builder(
                builder: (c) => TextButton(
                  onPressed: () => Scaffold.of(c).openDrawer(),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
          GetPage(
            name: RouteClass.map,
            page: () {
              opened = RouteClass.map;
              return const Scaffold(body: Text('map route'));
            },
          ),
        ],
      ),
    );
    await tester.tap(find.text('open'));
    await _settle(tester);
    // * The drawer is taller than the test screen: scroll to its end.
    await tester.drag(find.byType(Drawer), const Offset(0, -400));
    await _settle(tester);
    await tester.tap(find.text('Map'));
    await _settle(tester);
    expect(opened, RouteClass.map);
  });

  testWidgets(
    'stack sheet lists entries newest first and opens the tapped one',
    (tester) async {
      String? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StackSheet(
              entries: [
                _e('old', at: DateTime(2026, 1, 5, 9)),
                _e('new', at: DateTime(2026, 11, 5, 9)),
              ],
              onOpen: (id) async => opened = id,
            ),
          ),
        ),
      );
      await _settle(tester);
      expect(find.text('2 entries here'), findsOneWidget);
      final newTop = tester.getTopLeft(find.text('Entry new')).dy;
      final oldTop = tester.getTopLeft(find.text('Entry old')).dy;
      expect(newTop, lessThan(oldTop));
      await tester.tap(find.text('Entry old'));
      await _settle(tester);
      expect(opened, 'old');
    },
  );
}
