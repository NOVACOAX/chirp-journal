import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/widgets/vault/vault_close_guard.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  late VaultService vault;

  setUp(() {
    vault = VaultService()..state.value = VaultState.unlocked;
    VaultService.instance = vault;
  });

  tearDown(() {
    VaultService.instance = VaultService();
    Get.reset();
  });

  Future<void> showSheet(
    WidgetTester tester,
    List<JournalModel> entries,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              builder: (_) => VaultCloseGuard(
                entries: entries,
                child: Text(entries.first.json!),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a sheet showing an opened vault entry closes on lock', (
    tester,
  ) async {
    await showSheet(tester, [
      JournalModel(id: 'v', json: 'secret', privacyLevel: 2),
    ]);
    expect(find.text('secret'), findsOneWidget);

    vault.state.value = VaultState.locked;
    await tester.pumpAndSettle();

    expect(find.text('secret'), findsNothing);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a sheet with no vault entry stays open on lock', (tester) async {
    await showSheet(tester, [JournalModel(id: 'p', json: 'plain')]);

    vault.state.value = VaultState.locked;
    await tester.pumpAndSettle();

    expect(find.text('plain'), findsOneWidget);
  });
}
