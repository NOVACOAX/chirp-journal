import 'dart:async';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/app_actions.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// Records saves instead of writing to Hive.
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

/// Runs [body], ignoring errors from analytics, which needs Firebase.
Future<T> withoutAnalytics<T>(Future<T> Function() body) {
  final done = Completer<T>();
  runZonedGuarded(() async => done.complete(await body()), (e, _) {
    if (!'$e'.contains('Firebase') && !'$e'.contains('firebase')) throw e;
  });
  return done.future;
}

void main() {
  late _FakeEntries entries;

  setUp(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    entries =
        Get.put<JournalEntriesController>(_FakeEntries(), permanent: true)
            as _FakeEntries;
    selectedEntryId.value = '';
  });

  tearDown(() {
    Get.reset();
    NewEntries.clearAll();
  });

  test('starts a new entry with the prompt and selects it', () async {
    final entry = await withoutAnalytics(
      () => AppActions.startEntryFromPrompt(
        'gratitude-01',
        button: NewEntryButtonType.prompt,
      ),
    );
    expect(entries.saved, hasLength(1));
    expect(entries.saved.single.promptId, 'gratitude-01');
    expect(entries.saved.single.timestamp, isNotNull);
    expect(NewEntries.isNew(entry.id!), isTrue);
    expect(selectedEntryId.value, entry.id);
  });
}
