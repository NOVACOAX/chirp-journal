import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/people/person_page.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/personas.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// One person, in memory.
class _Store extends PersonaStore {
  String name = 'Sarah';

  @override
  Persona? byId(String id) => Persona(
    id: id,
    name: name,
    notes: '',
    summary: 'A friend.',
    entryIds: const [],
    updatedAt: DateTime(2026),
  );

  @override
  Future<void> rename(String id, String name) async {
    this.name = name;
    version.value++;
  }

  @override
  Future<void> editNotes(String id, String notes) async {}

  @override
  Future<void> refreshSummary(
    String id, {
    required Iterable<JournalModel> entries,
    AiService? ai,
  }) async {}
}

void main() {
  setUp(() {
    Get.testMode = true;
    PersonaStore.instance = _Store();
  });

  Future<void> rename(WidgetTester tester, String button) async {
    await tester.pumpWidget(const GetMaterialApp(home: PersonPage(id: 'p1')));
    await tester.pump();
    await tester.tap(find.byTooltip('Rename'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Sara');
    await tester.tap(find.text(button));
    // * The dialog fades out here, and its text field must still work.
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(AlertDialog), findsNothing);
  }

  testWidgets('cancelling a rename closes the dialog cleanly', (tester) async {
    await rename(tester, 'Cancel');
    expect(find.text('Sarah'), findsOneWidget);
  });

  testWidgets('saving a rename closes the dialog cleanly', (tester) async {
    await rename(tester, 'Save');
    expect(find.text('Sara'), findsOneWidget);
  });
}
