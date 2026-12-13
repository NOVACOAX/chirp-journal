import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/pdf/pdf_options.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/widgets/pdf/pdf_preview_screen.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/pdf/pdf_options_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _host(Widget sheet) => MaterialApp(home: Scaffold(body: sheet));

bool _ticked(WidgetTester tester, String label) => tester
    .widget<CheckboxListTile>(find.widgetWithText(CheckboxListTile, label))
    .value!;

void main() {
  final now = DateTime(2026, 12, 10, 12);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    allJournalEntries.clear();
    VaultService.instance = VaultService()..state.value = VaultState.unlocked;
  });

  tearDown(() => VaultService.instance = VaultService());

  testWidgets('share sheet starts with place, people and labels unticked', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(PdfOptionsSheet(job: PdfJob.share, onConfirm: (_, _) async {})),
    );
    await tester.pumpAndSettle();
    expect(find.text('Share as PDF'), findsOneWidget);
    expect(_ticked(tester, 'Photos'), isTrue);
    expect(_ticked(tester, 'Mood and feelings'), isTrue);
    expect(_ticked(tester, 'Place'), isFalse);
    expect(_ticked(tester, 'People'), isFalse);
    expect(_ticked(tester, 'Labels'), isFalse);
    expect(find.text('Include vault entries'), findsNothing);
  });

  testWidgets('share sheet remembers the last choice', (tester) async {
    PdfOptions? confirmed;
    await tester.pumpWidget(
      _host(
        PdfOptionsSheet(
          job: PdfJob.share,
          entry: JournalModel(id: 's', json: '[]', timestamp: now),
          onConfirm: (o, _) async => confirmed = o,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Place'));
    await tester.pump();
    await tester.ensureVisible(find.text('Share'));
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(confirmed?.place, isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _host(PdfOptionsSheet(job: PdfJob.share, onConfirm: (_, _) async {})),
    );
    await tester.pumpAndSettle();
    expect(_ticked(tester, 'Place'), isTrue);
  });

  testWidgets(
    'export sheet disables Create PDF when the range has no entries',
    (tester) async {
      allJournalEntries.add(
        JournalModel(id: 'old', json: '[]', timestamp: DateTime(2025, 3, 1)),
      );
      await tester.pumpWidget(
        _host(
          PdfOptionsSheet(
            job: PdfJob.export,
            now: now,
            onConfirm: (_, _) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Export as PDF'), findsOneWidget);
      expect(find.text('This month'), findsOneWidget);
      expect(find.text('No entries in this range'), findsOneWidget);
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Create PDF'),
      );
      expect(button.onPressed, isNull);
    },
  );

  testWidgets('export count follows the vault tick box', (tester) async {
    List<JournalModel>? sent;
    allJournalEntries.addAll([
      JournalModel(id: 'a', json: '[]', timestamp: DateTime(2026, 12, 2)),
      // * An opened vault entry.
      JournalModel(
        id: 'p',
        json: '[]',
        timestamp: DateTime(2026, 12, 3),
        privacyLevel: 2,
      ),
      // * Waiting for the vault: never exported.
      JournalModel(
        id: 'w',
        json: '[]',
        timestamp: DateTime(2026, 12, 4),
        privacyLevel: 1,
      ),
    ]);
    await tester.pumpWidget(
      _host(
        PdfOptionsSheet(
          job: PdfJob.export,
          now: now,
          onConfirm: (_, entries) async => sent = entries,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 entry'), findsOneWidget);
    expect(
      find.text('Anyone who opens this file can read these entries.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Include vault entries'));
    await tester.pump();
    expect(find.text('2 entries'), findsOneWidget);
    await tester.ensureVisible(find.text('Create PDF'));
    await tester.tap(find.text('Create PDF'));
    await tester.pumpAndSettle();
    expect(sent?.map((e) => e.id), ['a', 'p']);
  });

  testWidgets('no vault tick box while the vault is locked', (tester) async {
    VaultService.instance = VaultService()..state.value = VaultState.locked;
    await tester.pumpWidget(
      _host(
        PdfOptionsSheet(
          job: PdfJob.export,
          now: now,
          onConfirm: (_, _) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Include vault entries'), findsNothing);
  });

  test('the preview is tied to the first vault entry in the PDF', () {
    expect(
      vaultEntryIn([
        JournalModel(id: 'a', json: '[]', timestamp: now),
        JournalModel(id: 'v', json: '[]', timestamp: now, privacyLevel: 2),
      ]),
      'v',
    );
    expect(
      vaultEntryIn([JournalModel(id: 'a', json: '[]', timestamp: now)]),
      isNull,
    );
  });
}
