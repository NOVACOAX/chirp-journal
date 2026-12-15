import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The real controller on an in-memory Hive box, without the start-up work
/// that needs the rest of the app.
class _Entries extends JournalEntriesController {
  StreamSubscription<BoxEvent>? _watch;

  @override
  // ignore: must_call_super
  void onInit() {
    updateJournalEntriesList();
    _watch = journalBox.watch().listen((_) => updateJournalEntriesList());
  }

  @override
  // ignore: must_call_super
  void onClose() => _watch?.cancel();
}

class _Sync extends SyncService {
  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}

  @override
  void scheduleSoon() {}
}

/// A journal on in-memory Hive with media under [dir].
class JournalHarness {
  late Directory dir;
  static var _boxCount = 0;

  Future<void> setUp() async {
    dir = Directory.systemTemp.createTempSync('journal_harness');
    Directory('${dir.path}/media/images').createSync(recursive: true);
    SharedPreferences.setMockInitialValues({});
    // * The indexer's timer reads these 2 s in, when a test is that slow.
    AiSettings.useMemoryStore();
    Hive.init(dir.path);
    Hive.registerAdapter(JournalModelAdapter(), override: true);
    Hive.registerAdapter(AppDataAdapter(), override: true);
    _boxCount++;
    journalBox = await Hive.openBox<JournalModel>(
      'journal_$_boxCount',
      bytes: Uint8List(0),
    );
    appDataBox = await Hive.openBox<AppData>(
      'app_data_$_boxCount',
      bytes: Uint8List(0),
    );
    appData.value = AppData()..directory = dir.path;
    DraftEntries.reset();
    Get.put<SyncService>(_Sync());
    Get.put<JournalEntriesController>(_Entries());
  }

  Future<void> tearDown() async {
    Get.delete<JournalEntriesController>(force: true);
    Get.reset();
    DraftEntries.reset();
    NewEntries.clearAll();
    allJournalEntries.clear();
    journalEntriesList.clear();
    compiledJournalEntriesList.clear();
    await journalBox.close();
    await appDataBox.close();
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  }

  /// Puts a new journal controller in, as opening the journal does.
  void openJournal() => Get.put<JournalEntriesController>(_Entries());

  /// Saves [e] through the controller, as the app does.
  Future<JournalModel> save(JournalModel e) async {
    await JournalEntriesController.instance.saveEntriesToLocalStorage(e);
    return e;
  }

  /// Writes [bytes] as the stored photo [name].
  void photo(String name, List<int> bytes) =>
      File('${dir.path}/media/images/$name').writeAsBytesSync(bytes);
}
