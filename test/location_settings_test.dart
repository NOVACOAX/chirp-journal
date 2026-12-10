import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/screens/settings/location_settings.dart';
import 'package:chirp_journal/services/places.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'support/fake_location.dart';

bool _on(WidgetTester tester, String title) => tester
    .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, title))
    .value;

void main() {
  late FakeLocationSource source;
  var saves = 0;

  setUp(() {
    appData.value = AppData();
    source = FakeLocationSource(accessResult: LocationAccess.denied);
    Places.instance = Places(source);
    saves = 0;
    Places.saveAppData = (data) async {
      saves++;
      appData.value = data;
      appData.refresh();
    };
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      const GetMaterialApp(home: LocationSettingsScreen()),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'turning on Save places asks for permission and stays on when granted',
    (tester) async {
      source.requestResult = LocationAccess.granted;
      await pump(tester);
      expect(find.text('Location'), findsOneWidget);
      expect(_on(tester, 'Save places'), isFalse);
      await tester.tap(find.text('Save places'));
      await tester.pumpAndSettle();
      expect(source.requestCalls, 1);
      expect(appData.value.saveLocation, isTrue);
      expect(_on(tester, 'Save places'), isTrue);
    },
  );

  testWidgets(
    'refused permission flips the switch back and shows how to allow it',
    (tester) async {
      source.requestResult = LocationAccess.deniedForever;
      await pump(tester);
      await tester.tap(find.text('Save places'));
      await tester.pumpAndSettle();
      expect(appData.value.saveLocation, isFalse);
      expect(_on(tester, 'Save places'), isFalse);
      expect(find.textContaining('Settings'), findsWidgets);
    },
  );

  testWidgets('switch shows off when permission was revoked since', (
    tester,
  ) async {
    appData.value.saveLocation = true;
    source.accessResult = LocationAccess.denied;
    await pump(tester);
    expect(_on(tester, 'Save places'), isFalse);
    expect(appData.value.saveLocation, isFalse);
    expect(saves, 1);
  });

  testWidgets('turning Save places off needs no permission', (tester) async {
    appData.value.saveLocation = true;
    source.accessResult = LocationAccess.granted;
    await pump(tester);
    expect(_on(tester, 'Save places'), isTrue);
    await tester.tap(find.text('Save places'));
    await tester.pumpAndSettle();
    expect(appData.value.saveLocation, isFalse);
    expect(source.requestCalls, 0);
  });

  testWidgets("Look up place names subtitle mentions the phone's map service", (
    tester,
  ) async {
    await pump(tester);
    expect(_on(tester, 'Look up place names'), isTrue);
    expect(find.textContaining("phone's map service"), findsOneWidget);
    await tester.tap(find.text('Look up place names'));
    await tester.pumpAndSettle();
    expect(appData.value.lookUpPlaceNames, isFalse);
  });
}
