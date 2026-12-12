import 'package:chirp_journal/screens/settings/notifications.dart';
import 'package:chirp_journal/services/notifications.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    NotificationService.instance.permissionOverride = () async => true;
  });

  testWidgets('clip reminder switch and time picker', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: NotificationScreen()));
    final toggle = find.widgetWithText(
      SwitchListTile,
      'One second a day reminder',
    );
    await tester.scrollUntilVisible(toggle, 100);
    expect(find.text('8:00 PM'), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(NotificationService.instance.prefs.clipEnabled, isTrue);
    expect(find.text('8:00 PM'), findsOneWidget);
  });
}
