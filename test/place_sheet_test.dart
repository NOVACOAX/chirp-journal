import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/places.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/place_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';

import 'support/fake_location.dart';
import 'support/journal_harness.dart';

void main() {
  final h = JournalHarness();
  late FakeLocationSource source;
  late JournalModel entry;
  late DateTime before;

  setUp(() async {
    await h.setUp();
    source = FakeLocationSource(
      fix: const PlaceFix(-1.2676, 36.8108),
      placemarkResult: const Placemark(
        subLocality: 'Westlands',
        locality: 'Nairobi',
      ),
    );
    Places.instance = Places(source);
    entry = await h.save(
      JournalModel(
        id: 'e',
        json: '[{"insert":"hi\\n"}]',
        timestamp: DateTime(2026, 12, 1),
        latitude: 51.5,
        longitude: -0.12,
        address: 'London',
      ),
    );
    before = entry.updatedAt;
    await Future<void>.delayed(const Duration(milliseconds: 2));
  });
  tearDown(h.tearDown);
  tearDownAll(() async => Hive.close());

  Future<void> open(WidgetTester tester, {PickPlace? pick}) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) => TextButton(
              onPressed: () => showPlaceSheet(entry, pick: pick),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  JournalModel saved() => journalBox.get('e')!;

  testWidgets('editing the name changes only address', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'Home');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(saved().address, 'Home');
    expect(saved().latitude, 51.5);
    expect(saved().longitude, -0.12);
    expect(saved().updatedAt.isAfter(before), isTrue);
  });

  testWidgets('a typed name is kept when the sheet is dismissed', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'Home');
    await tester.tapAt(const Offset(20, 20)); // outside the sheet
    await tester.pumpAndSettle();
    expect(find.text('Place'), findsNothing);
    expect(saved().address, 'Home');
  });

  testWidgets('a name left untouched is not saved on dismiss', (tester) async {
    await open(tester);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(saved().updatedAt, before);
  });

  testWidgets('Use where I am now sets coordinates and looks up the name', (
    tester,
  ) async {
    source.accessResult = LocationAccess.denied;
    source.requestResult = LocationAccess.granted;
    await open(tester);
    await tester.tap(find.text('Use where I am now'));
    await tester.pumpAndSettle();
    expect(source.requestCalls, 1);
    expect(saved().latitude, -1.2676);
    expect(saved().longitude, 36.8108);
    expect(saved().address, 'Westlands, Nairobi');
  });

  testWidgets('Use where I am now shows a note when refused', (tester) async {
    source.accessResult = LocationAccess.denied;
    source.requestResult = LocationAccess.deniedForever;
    await open(tester);
    await tester.tap(find.text('Use where I am now'));
    await tester.pumpAndSettle();
    expect(saved().latitude, 51.5);
    expect(find.textContaining('Settings'), findsOneWidget);
  });

  testWidgets('Remove place clears latitude, longitude and address', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.text('Remove place'));
    await tester.pumpAndSettle();
    expect(saved().latitude, isNull);
    expect(saved().longitude, isNull);
    expect(saved().address, isNull);
    expect(saved().updatedAt.isAfter(before), isTrue);
  });

  testWidgets('Choose on map result sets coordinates', (tester) async {
    PlaceFix? started;
    await open(
      tester,
      pick: ({start}) async {
        started = start;
        return const PlaceFix(48.8566, 2.3522);
      },
    );
    await tester.tap(find.text('Choose on map'));
    await tester.pumpAndSettle();
    expect(started?.lat, 51.5);
    expect(saved().latitude, 48.8566);
    expect(saved().longitude, 2.3522);
    expect(saved().address, 'Westlands, Nairobi');
  });

  testWidgets('a cancelled map pick changes nothing', (tester) async {
    await open(tester, pick: ({start}) async => null);
    await tester.tap(find.text('Choose on map'));
    await tester.pumpAndSettle();
    expect(saved().latitude, 51.5);
    expect(saved().updatedAt, before);
  });

  testWidgets('no Remove place on an entry without one', (tester) async {
    entry
      ..latitude = null
      ..longitude = null
      ..address = null;
    await h.save(entry);
    await open(tester);
    expect(find.text('Remove place'), findsNothing);
    expect(find.text('Use where I am now'), findsOneWidget);
  });

  test('lookups off: a new place drops the old name', () async {
    appData.value.lookUpPlaceNames = false;
    await setPlace(entry, const PlaceFix(1, 2));
    expect(saved().address, isNull);
    expect(saved().latitude, 1);
  });
}
