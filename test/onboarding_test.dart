import 'package:chirp_journal/screens/onboarding/onboarding_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(Onboarding.useMemoryStore);

  test('onboarding shows once', () {
    expect(Onboarding.shouldShow(entries: 0), isTrue);
    expect(Onboarding.shouldShow(entries: 3), isFalse);
    Onboarding.markSeen();
    expect(Onboarding.shouldShow(entries: 0), isFalse);
  });

  testWidgets('Not now finishes without downloading', (tester) async {
    var asked = 0;
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingPage(
          showNib: false,
          setUpNib: (_) async {
            asked++;
            return true;
          },
          onDone: () => finished = true,
        ),
      ),
    );
    expect(find.text('Write a little, often'), findsOneWidget);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Set up Nib'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(asked, 0);
    expect(finished, isTrue);
    expect(Onboarding.shouldShow(entries: 0), isFalse);
  });

  testWidgets('Set up Nib asks to download, then finishes', (tester) async {
    var asked = 0;
    var finished = false;
    await tester.pumpWidget(
      MaterialApp(
        home: OnboardingPage(
          showNib: false,
          setUpNib: (_) async {
            asked++;
            return false;
          },
          onDone: () => finished = true,
        ),
      ),
    );
    for (var i = 0; i < 2; i++) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Set up Nib'));
    await tester.pumpAndSettle();
    expect(asked, 1);
    expect(finished, isTrue);
  });
}
