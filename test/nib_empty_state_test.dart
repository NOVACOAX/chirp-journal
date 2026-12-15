import 'package:chirp_journal/screens/home/home.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/nib/nib_empty_state.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  tearDown(() => journalEntriesList.clear());

  testWidgets('empty Home shows Nib', (tester) async {
    journalEntriesList.clear();
    await tester.pumpWidget(const GetMaterialApp(home: Home()));
    await tester.pump();
    expect(find.byType(NibEmptyState), findsOneWidget);
    expect(find.byType(NibMascot), findsOneWidget);
    expect(find.text('Your journal is empty'), findsOneWidget);
  });

  testWidgets('NibEmptyState shows its title, body and action', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NibEmptyState(
            motion: NibAnimation.peek,
            title: 'Nothing here',
            body: 'Yet.',
            action: TextButton(onPressed: () {}, child: const Text('Go')),
          ),
        ),
      ),
    );
    expect(find.text('Nothing here'), findsOneWidget);
    expect(find.text('Yet.'), findsOneWidget);
    expect(find.text('Go'), findsOneWidget);
  });
}
