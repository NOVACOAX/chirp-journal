import 'package:chirp_journal/config/quick_actions.dart';
import 'package:chirp_journal/services/app_actions.dart';
import 'package:chirp_journal/services/notification_planner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/journal_harness.dart';

void main() {
  final h = JournalHarness();
  final opened = <DateTime>[];

  setUp(() async {
    await h.setUp();
    opened.clear();
    AppActions.addClip = (day) async {
      opened.add(day);
      return false;
    };
  });
  tearDown(h.tearDown);

  for (final action in [clipReminderPayload, quickTodaysClip]) {
    testWidgets('$action opens the add sheet for today', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      AppActions.handle(action);
      await tester.pump();
      await tester.pump();
      final now = DateTime.now();
      expect(opened, [DateTime(now.year, now.month, now.day)]);
    });
  }
}
