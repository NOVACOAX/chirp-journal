import 'dart:async';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/prompts/prompts_screen.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

class _FakeEntries extends JournalEntriesController {
  final saved = <JournalModel>[];

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}

  @override
  Future<void> saveEntriesToLocalStorage(dynamic entries) async {
    saved.add(entries as JournalModel);
  }
}

void main() {
  late _FakeEntries entries;

  setUp(() {
    entries =
        Get.put<JournalEntriesController>(_FakeEntries(), permanent: true)
            as _FakeEntries;
  });

  tearDown(() {
    Get.reset();
    NewEntries.clearAll();
  });

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(
      GetMaterialApp(
        getPages: [
          GetPage(name: RouteClass.journal, page: () => const SizedBox()),
        ],
        home: const PromptsScreen(),
      ),
    );
    await tester.pump();
  }

  testWidgets('lists every topic', (tester) async {
    await show(tester);
    for (final t in PromptTopic.values) {
      await tester.scrollUntilVisible(
        find.text(t.title),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(t.title), findsOneWidget);
    }
  });

  testWidgets('tapping a prompt starts an entry from it', (tester) async {
    await runZonedGuarded(
      () async {
        await show(tester);
        await tester.tap(find.text(prompts.first.text));
        await tester.pump();
      },
      (e, _) {
        if (!'$e'.toLowerCase().contains('firebase')) throw e;
      },
    );
    expect(entries.saved.single.promptId, prompts.first.id);
  });
}
