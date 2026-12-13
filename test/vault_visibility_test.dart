import 'dart:async';
import 'dart:io';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/map/map_data.dart';
import 'package:chirp_journal/services/badges.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/home_rows.dart';
import 'package:chirp_journal/services/mood_stats.dart';
import 'package:chirp_journal/services/notification_planner.dart';
import 'package:chirp_journal/services/pdf/pdf_options.dart';
import 'package:chirp_journal/services/prompts.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/services/streaks.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/services/vault/vault_entries.dart';
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

/// What the app's lists hold in one vault state.
class _View {
  _View()
    : all = List.of(allJournalEntries),
      visible = List.of(journalEntriesList);

  final List<JournalModel> all;
  final List<JournalModel> visible;
}

Set<String> ids(Iterable<JournalModel> entries) => {
  for (final e in entries) e.id!,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final now = DateTime(2026, 12, 13, 12);
  final lastYear = DateTime(2025, 12, 13, 9);
  late Directory tempDir;
  late VaultService vault;
  late _View locked, unlocked;
  late String vaultPrompt;

  JournalModel rich(
    String id,
    DateTime at, {
    int privacy = 0,
    int mood = 1,
    String? promptId,
    bool photo = true,
  }) => JournalModel(
    id: id,
    json: '[{"insert":"words of $id\\n"}]',
    timestamp: at,
    updatedAt: at,
    privacyLevel: privacy,
    mood: mood,
    latitude: 51.5,
    longitude: -0.1,
    address: 'Place of $id',
    images: photo ? ['$id.jpg'] : [],
    promptId: promptId,
    kind: 'tea',
    people: ['Sam'],
  );

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('vault_visibility_test');
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    appData.value = AppData()..directory = tempDir.path;
    DraftEntries.reset();
    Hive.init(tempDir.path);
    Hive.registerAdapter(JournalModelAdapter(), override: true);
    Hive.registerAdapter(AppDataAdapter(), override: true);
    journalBox = await Hive.openBox<JournalModel>('journal_entries_uid-1');
    appDataBox = await Hive.openBox<AppData>('AppData');
    Get.put<SyncService>(_Sync());
    Get.put<JournalEntriesController>(_Entries());
    vault = VaultService()..pinIterations = 1000;
    VaultService.instance = vault;
    await vault.open('uid-1');

    for (final id in ['p', 'v']) {
      File('${tempDir.path}/media/images/$id.jpg')
        ..createSync(recursive: true)
        ..writeAsStringSync('photo $id');
    }
    final plain = rich('p', lastYear, mood: 4);
    // * The prompt today would be without the vault: a vault entry that
    // * used it must not change it.
    vaultPrompt = promptForDay(now, lean: MoodLean.none, entries: [plain]).id;
    await journalBox.put('p', plain..promptId = 'p-prompt');
    await journalBox.put('v', rich('v', lastYear, privacy: 1));
    await journalBox.put(
      'v2',
      rich(
        'v2',
        DateTime(2026, 12, 12, 10),
        privacy: 1,
        promptId: vaultPrompt,
        photo: false,
      ),
    );
    await vault.setUp('482913');
    // * Waiting for the vault: added after setup, held out of sealing.
    vault.hold('w');
    await journalBox.put('w', rich('w', lastYear, privacy: 1));

    await vault.lock();
    locked = _View();
    await vault.unlockWithPin('482913');
    await VaultMediaQueue.ready('v.jpg');
    unlocked = _View();
  });

  tearDown(() async {
    await vault.close();
    VaultEntries.close();
    VaultMediaQueue.cancel();
    Get.reset();
    allJournalEntries.clear();
    journalEntriesList.clear();
    clipEntriesList.clear();
    await Hive.deleteFromDisk();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('the fixture: two vault entries, one waiting, one plain', () {
    expect(ids(locked.all), {'p', 'v', 'v2', 'w'});
    expect(journalBox.get('v')!.isVaultStub, isTrue);
    expect(journalBox.get('w')!.waitingForVault, isTrue);
    expect(unlocked.all.firstWhere((e) => e.id == 'v').json, contains('of v'));
  });

  test('Home, Media, Calendar and search lists: locked shows only the plain '
      'entry; unlocked adds the vault entry', () {
    expect(ids(locked.visible), {'p'});
    expect(ids(unlocked.visible), {'p', 'v', 'v2'});
    List<String> searched(_View view) => [
      for (final d in buildSearchDocuments([
        for (final e in view.visible) SearchSource.fromEntry(e),
      ]))
        d.id,
    ];
    expect(searched(locked), ['p']);
    expect(searched(unlocked).toSet(), {'p', 'v', 'v2'});
  });

  test("map: the vault entry's place only while unlocked; waiting never", () {
    expect(ids(mappableEntries(locked.all)), {'p'});
    expect(ids(mappableEntries(unlocked.all)), {'p', 'v', 'v2'});
  });

  test('mood analytics: vault mood only while unlocked', () {
    expect(ids(moodAnalyticsEntries(locked.visible)), {'p'});
    expect(ids(moodAnalyticsEntries(unlocked.visible)), {'p', 'v', 'v2'});
  });

  test('badge counts: locked counts only the plain entry; unlocked counts '
      'the vault one too', () {
    final streak = computeStreak(writtenDays(locked.all, const [], now), now);
    final shut = badgeCounts(locked.all, streak);
    expect(shut[BadgeKind.entries], 1);
    expect(shut[BadgeKind.photos], 1);
    expect(shut[BadgeKind.prompts], 1);
    final open = badgeCounts(unlocked.all, streak);
    expect(open[BadgeKind.entries], 3);
    expect(open[BadgeKind.photos], 2);
    expect(open[BadgeKind.prompts], 2);
  });

  test('streak written days are the same locked and unlocked', () {
    final shut = writtenDays(locked.all, const [], now);
    expect(writtenDays(unlocked.all, const [], now), shut);
    expect(shut, contains(DateTime(2026, 12, 12)));
  });

  test('On This Day, notifications and prompt history never see vault or '
      'waiting entries, locked or not', () {
    for (final view in [locked, unlocked]) {
      expect(ids(onThisDayEntries(view.visible, now)), {'p'});
      expect(ids(onThisDayEntries(view.all, now)), {'p'});
      expect(notifiableEntryTimes(view.visible), [lastYear]);
      expect(notifiableEntryTimes(view.all), [lastYear]);
      expect(
        promptForDay(now, lean: MoodLean.none, entries: view.visible).id,
        vaultPrompt,
      );
    }
  });

  test('prompt mood lean is the same locked and unlocked', () {
    expect(moodLean(locked.visible, now), MoodLean.none);
    expect(moodLean(unlocked.visible, now), MoodLean.none);
    expect(moodLean(unlocked.all, now), MoodLean.none);
  });

  test('PDF selection: never stubs or waiting; opened vault entries only '
      'with includeVault', () {
    List<String> pick(_View view, bool includeVault) => [
      for (final e in selectEntriesForExport(
        view.all,
        from: DateTime(2025),
        to: now,
        includeVault: includeVault,
      ))
        e.id!,
    ];
    expect(pick(locked, true), ['p']);
    expect(pick(unlocked, false), ['p']);
    expect(pick(unlocked, true).toSet(), {'p', 'v', 'v2'});
  });

  test('ZIP export: locked has no vault text and no .cjm; includeVault adds '
      'the opened entry and its plain photo', () {
    final media = '${tempDir.path}/media';
    final shut = entriesForZipExport(locked.all, includeVault: true);
    expect(ids(shut), {'p'});
    final shutFiles = mediaForZipExport(shut, media);
    expect([for (final f in shutFiles) f.zipName], ['media/images/p.jpg']);

    expect(ids(entriesForZipExport(unlocked.all, includeVault: false)), {'p'});
    final open = entriesForZipExport(unlocked.all, includeVault: true);
    expect(ids(open), {'p', 'v', 'v2'});
    expect(
      open.firstWhere((e) => e.id == 'v').toJson()['json'],
      contains('of v'),
    );
    final openFiles = mediaForZipExport(open, media);
    expect(
      {for (final f in openFiles) f.zipName},
      {'media/images/p.jpg', 'media/images/v.jpg'},
    );
    expect(
      openFiles
          .firstWhere((f) => f.zipName.endsWith('v.jpg'))
          .file
          .readAsStringSync(),
      'photo v',
    );
    for (final f in [...shutFiles, ...openFiles]) {
      expect(f.zipName, isNot(endsWith('.cjm')));
    }
  });

  test('search vaultOnly keeps only vault entries', () {
    final sources = [
      for (final e in unlocked.visible) SearchSource.fromEntry(e),
    ];
    const filter = SearchFilters(vaultOnly: true);
    expect(filter.isEmpty, isFalse);
    expect(
      {
        for (final s in sources)
          if (filter.matches(s)) s.id,
      },
      {'v', 'v2'},
    );
    expect(sources.firstWhere((s) => s.id == 'p').inVault, isFalse);
  });
}
