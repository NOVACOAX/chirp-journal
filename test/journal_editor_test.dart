import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/journal/journal.dart';
import 'package:chirp_journal/screens/journal/journal_page.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

const _text = '[{"insert":"Went for a walk.\\n"}]';

/// Records saves instead of writing to Hive.
class _FakeEntries extends JournalEntriesController {
  final saved = <String?>[];

  // Skips the Hive box the real one opens.
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}

  @override
  Future<void> saveEntriesToLocalStorage(dynamic entries) async {
    saved.add((entries as JournalModel).json);
  }
}

void main() {
  late _FakeEntries entries;

  setUp(() {
    KeyboardVisibilityTesting.setVisibilityForTesting(false);
    entries =
        Get.put<JournalEntriesController>(_FakeEntries(), permanent: true)
            as _FakeEntries;
    journalEntriesList.value = [
      JournalModel(id: 'e1', json: _text, timestamp: DateTime(2026, 12, 8, 9)),
    ];
    selectedEntryId.value = '';
  });

  tearDown(() {
    Get.reset();
    NewEntries.clearAll();
    journalEntriesList.clear();
    selectedEntryId.value = '';
  });

  /// Shows the editor for e1 while [open] is true.
  Future<void> show(WidgetTester tester, {required bool open}) async {
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: open ? const Journal(entryId: 'e1') : const SizedBox(),
        ),
      ),
    );
    // Lets the editor's speed dial finish its first-frame timer.
    await tester.pump(const Duration(milliseconds: 1));
  }

  group('Journal closing', () {
    testWidgets('does not save an entry that was only looked at', (
      tester,
    ) async {
      await show(tester, open: true);
      await show(tester, open: false);
      expect(entries.saved, isEmpty);
    });

    testWidgets('saves an edit', (tester) async {
      await show(tester, open: true);
      tester
          .widget<QuillEditor>(find.byType(QuillEditor))
          .controller
          .document
          .insert(0, 'Rain. ');
      await tester.pump(const Duration(milliseconds: 1));
      await show(tester, open: false);
      expect(entries.saved, ['[{"insert":"Rain. Went for a walk.\\n"}]']);
    });

    testWidgets('forgets that the entry is new', (tester) async {
      NewEntries.mark('e1');
      await show(tester, open: true);
      expect(NewEntries.isNew('e1'), isTrue);
      await show(tester, open: false);
      expect(NewEntries.isNew('e1'), isFalse);
    });
  });

  group('openEntry', () {
    testWidgets('closes the selected entry first, so its save lands before the '
        'route reads it', (tester) async {
      final events = <String>[];
      selectedEntryId.value = 'e1';
      await tester.pumpWidget(
        GetMaterialApp(
          getPages: [
            GetPage(
              name: RouteClass.journal,
              page: () => _Probe(onInit: () => events.add('route opened')),
            ),
          ],
          home: Obx(
            () => selectedEntryId.value.isEmpty
                ? const SizedBox()
                : _Probe(
                    key: ValueKey(selectedEntryId.value),
                    onDispose: () => events.add('pane saved'),
                  ),
          ),
        ),
      );

      openEntry('e1');
      await tester.pumpAndSettle();
      expect(selectedEntryId.value, '');
      expect(events, ['pane saved', 'route opened']);
    });

    testWidgets('leaves a different selection alone', (tester) async {
      selectedEntryId.value = 'other';
      await tester.pumpWidget(
        GetMaterialApp(
          getPages: [
            GetPage(name: RouteClass.journal, page: () => const SizedBox()),
          ],
          home: const SizedBox(),
        ),
      );
      openEntry('e1');
      await tester.pumpAndSettle();
      expect(selectedEntryId.value, 'other');
    });
  });
}

class _Probe extends StatefulWidget {
  final VoidCallback? onInit;
  final VoidCallback? onDispose;

  const _Probe({super.key, this.onInit, this.onDispose});

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.onInit?.call();
  }

  @override
  void dispose() {
    widget.onDispose?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
