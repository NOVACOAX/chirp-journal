import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/screens/settings/location_settings.dart';
import 'package:chirp_journal/services/places.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/places_backfill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'support/fake_location.dart';

class _Places extends Places {
  _Places() : super(FakeLocationSource());
  int runs = 0;
  bool waitForCancel = false;

  @override
  Future<BackfillResult> findPlacesFromPhotos({
    void Function(int done, int total)? onProgress,
    Duration lookupGap = const Duration(milliseconds: 1100),
    bool Function()? isCancelled,
  }) async {
    runs++;
    if (waitForCancel) {
      while (!(isCancelled?.call() ?? false)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return const BackfillResult(checked: 120, found: 3, named: 0);
    }
    onProgress?.call(1, 2);
    return const BackfillResult(checked: 120, found: 37, named: 0);
  }
}

void main() {
  test('backfillMessage counts and explains gallery photos', () {
    expect(
      backfillMessage(const BackfillResult(checked: 0, found: 0, named: 0)),
      'No entries with photos are missing a place.',
    );
    expect(
      backfillMessage(const BackfillResult(checked: 3, found: 3, named: 0)),
      'Found places for 3 of 3 entries.',
    );
    expect(
      backfillMessage(const BackfillResult(checked: 120, found: 37, named: 0)),
      'Found places for 37 of 120 entries. Photos picked from the gallery '
      'often have their location removed.',
    );
    expect(
      backfillMessage(const BackfillResult(checked: 0, found: 0, named: 4)),
      'No entries with photos are missing a place. Named 4 places.',
    );
    expect(
      backfillMessage(const BackfillResult(checked: 1, found: 1, named: 1)),
      'Found places for 1 of 1 entry. Named 1 place.',
    );
  });

  testWidgets('Settings runs the sweep and shows the result', (tester) async {
    appData.value = AppData();
    final places = _Places();
    Places.instance = places;
    await tester.pumpWidget(
      const GetMaterialApp(home: LocationSettingsScreen()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find places from your photos'));
    await tester.pumpAndSettle();
    expect(places.runs, 1);
    expect(find.textContaining('Found places for 37 of 120'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Found places'), findsNothing);
  });

  testWidgets('Cancel stops the sweep and shows what it found', (tester) async {
    appData.value = AppData();
    final places = _Places()..waitForCancel = true;
    Places.instance = places;
    await tester.pumpWidget(
      const GetMaterialApp(home: LocationSettingsScreen()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find places from your photos'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Cancel'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('Found places for 3 of 120'), findsOneWidget);
  });
}
