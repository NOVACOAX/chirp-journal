import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart' as firestore;
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/user_model.dart';
import 'package:chirp_journal/services/ai/ai_index.dart';
import 'package:chirp_journal/services/ai/ai_indexer.dart';
import 'package:chirp_journal/services/ai/ai_downloads.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/nib_memory.dart';
import 'package:chirp_journal/services/ai/personas.dart';
import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/app_actions.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/let_go_log.dart';
import 'package:chirp_journal/services/streak_service.dart';
import 'package:chirp_journal/services/media_cleanup.dart';
import 'package:chirp_journal/services/home_widget_sync.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/notifications.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/services/vault/vault_entries.dart';
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/shared/theme_settings.dart';
import 'package:chirp_journal/shared/variables.dart';

/// Sorts entries newest first. Entries without a timestamp (e.g. from a bad
/// import) sort last instead of crashing the app.
int compareEntriesNewestFirst(JournalModel a, JournalModel b) {
  final at = a.timestamp, bt = b.timestamp;
  if (at == null && bt == null) return 0;
  if (at == null) return 1;
  if (bt == null) return -1;
  return bt.compareTo(at);
}

/// The `UserController` class in Dart manages user authentication and data retrieval using Firebase
/// services.
class UserController extends GetxController {
  static UserController get instance => Get.find();

  StreamSubscription<firestore.DocumentSnapshot<Map<String, dynamic>>>?
  userListener;

  AccountService get _accounts => AccountService.instance;

  /// The journal box that's open, so a change of account kind for the
  /// same journal (disconnecting Firebase) doesn't close and reopen it.
  String? _openUid;

  @override
  void onReady() {
    super.onReady();
    ever<AppAccount?>(_accounts.account, _initialScreen);
    ever<ServerProfile?>(_accounts.serverProfile, (_) {
      if (_accounts.isServer) _loadServerUser();
    });
    _initialScreen(_accounts.account.value);
  }

  /// The `_initialScreen` function checks if a user is logged in and navigates to the appropriate
  /// screen while handling journal entries.
  ///
  /// Args:
  ///   user (User): The `user` parameter in the `_initialScreen` function is of type `User?`, which
  /// means it can either be a `User` object or `null`. The function checks if the `user` is `null` and
  /// then navigates to different screens based on that condition.
  void _initialScreen(AppAccount? user) async {
    updateUserData();
    if (user != null && user.uid == _openUid) return;
    if (user == null) {
      _openUid = null;
      Get.offAllNamed(RouteClass.welcome);
      // if (Get.isRegistered<JournalEntriesController>()) {
      //   Get.delete<JournalEntriesController>(force: true);
      // }
      // await AppFunctions().closeJournalBox();
      clear();
    } else {
      // * Open the journal box and register the controller before showing
      // * the home screen; its widgets read both immediately.
      _openUid = user.uid;
      // * First: switching accounts locks the last one's vault while its
      // * journal box is still open.
      await VaultService.instance.open(user.uid);
      await AppFunctions().initializeJournalBox(user.uid);
      await LetGoLog.instance.open(user.uid);
      try {
        await PersonaStore.instance.open(user.uid);
        PersonaStore.instance.onChanged = () {
          if (Get.isRegistered<SyncService>()) {
            SyncService.instance.scheduleSoon();
          }
        };
        recallExtras = (message) async => AiSettings.personas
            ? PersonaStore.instance.excerptsFor(message)
            : const [];
        await AiIndex.instance.open(user.uid);
      } catch (e) {
        debugPrint('Could not open the AI index: $e');
      }
      await StreakService.instance.open(user.uid);
      if (!Get.isRegistered<JournalEntriesController>()) {
        Get.put<JournalEntriesController>(
          JournalEntriesController(),
          permanent: true,
        );
      }
      Get.offAllNamed(RouteClass.wrapper);
    }
  }

  /// The `updateUserData` function listens to the user document from Firestore based on the current user's ID
  /// and updates the user interface accordingly.
  void updateUserData() {
    // * One listener at a time, and none while signed out: `.doc(null)`
    // * would point at a random doc id, which the rules (rightly) deny.
    userListener?.cancel();
    userListener = null;
    if (_accounts.isServer) {
      _loadServerUser();
      _accounts.refreshServerProfile();
      return;
    }
    final String? id = _accounts.isFirebase ? _accounts.uid : null;
    if (id == null) return;
    userListener = firestore.FirebaseFirestore.instance
        .collection('users')
        .doc(id)
        .snapshots()
        .listen(
          (docSnapshot) {
            if (docSnapshot.exists) {
              if (kDebugMode) {
                print('Firestore user doc: ${docSnapshot.data()}');
              }
              final userModel = UserModel.fromDocumentSnapshot(
                doc: docSnapshot,
              );
              _accounts.linkedServer.value = LinkedServer.fromJson(
                docSnapshot.data()?['server'],
              );
              userData.value = userModel;
              userData.refresh();
            } else {
              userData.value = UserModel();
              userData.refresh();
            }
          },
          onError: (Object e) {
            if (kDebugMode) {
              print('User doc listener error: $e');
            }
          },
        );
  }

  Future<void> _loadServerUser() async {
    final model = await _accounts.serverUserModel();
    if (!_accounts.isServer || model.id != _accounts.uid) return;
    userData.value = model;
    userData.refresh();
  }

  /// The `clear` function resets user data and closes the journal box in a Dart application.
  Future<void> clear() async {
    // * Locks the vault (saving open vault editors and deleting decrypted
    // * media) while the journal is still open.
    await VaultService.instance.close();
    userListener?.cancel();
    _accounts.linkedServer.value = null;
    userData.value = UserModel();
    userData.refresh();

    AppData initialData = appData.value;
    initialData.backupEmail = null;
    AppDataController().updateData(initialData);
    // * Before sync lets go of its waiters, so a streak check waiting on
    // * the first sync finds the account gone.
    await StreakService.instance.close();
    if (Get.isRegistered<SyncService>()) await SyncService.instance.signedOut();

    if (Get.isRegistered<JournalEntriesController>()) {
      Get.delete<JournalEntriesController>(force: true);
    }
    NewEntries.clearAll();
    await HomeWidgetSync.update(clipDay: null);
    await DraftEntries.discardAll();
    await AppFunctions().closeJournalBox();
    await LetGoLog.instance.close();
    // * End the AI run for this account before its stores close; the
    // * shutdown ends a native call in progress. Downloads keep their
    // * partial files for the next sign-in.
    final stopping = AiIndexer.instance.stop();
    await AiService.instance.shutDown();
    await stopping;
    await AiDownloads.instance.cancelAll();
    await AiIndex.instance.close();
    await PersonaStore.instance.close();
  }
}

/// The `JournalEntriesController` class in Dart manages journal entries, including updating, deleting,
/// saving to local storage, and handling media attachments.
class JournalEntriesController extends GetxController {
  // * A getter, not a field: a static field caches the first instance and
  // * keeps pointing at the deleted controller after sign-out/sign-in.
  static JournalEntriesController get instance => Get.find();

  StreamSubscription<BoxEvent>? _boxSubscription;
  Timer? _searchIndexDebounce;
  int _searchIndexGeneration = 0;

  @override
  void onInit() async {
    super.onInit();
    updateJournalEntriesList();
    initializeCount();
    _boxSubscription = journalBox.watch().listen((event) {
      //* Update journalEntriesList whenever journalBox changes
      updateJournalEntriesList();
    });
    // * After the first list build: tombstones are hidden anyway, so this
    // * must not delay startup.
    purgeExpiredTombstones();
    // * Deletes rant media left behind if the app was killed mid-rant.
    // * Here, not in main(): it needs the box's entries. Queued before any
    // * rant a quick action opens below can track new media.
    DraftEntries.sweepOnStart(journalBox.values);
    // * Plain copies of vault media left behind if the app was killed
    // * while the vault was unlocked.
    _sweepDecryptedVaultMedia();
    // * Media no journal on this phone lists any more. A day's grace keeps
    // * files just added to an entry that isn't saved yet.
    deleteUnusedMedia(
      olderThan: DateTime.now().subtract(const Duration(days: 1)),
    );
    // * A notification tap or quick action may be waiting for the journal.
    AppActions.journalReady();
    _sync?.journalOpened();
  }

  Future<void> _sweepDecryptedVaultMedia() async {
    try {
      final uid = Get.isRegistered<AccountService>()
          ? AccountService.instance.uid
          : null;
      final path = journalBox.path;
      if (uid == null || path == null) return;
      await DecryptedMedia.sweepOnStart(
        uid,
        keep: await mediaInUseOnPhone(File(path).parent),
      );
    } catch (e) {
      debugPrint('Could not sweep decrypted vault media: $e');
    }
  }

  /// Rebuilds the entry lists from the box, newest first: every live entry
  /// in [allJournalEntries] (a vault stub replaced by its opened entry
  /// while the vault is unlocked), then split into [journalEntriesList]
  /// (nothing hidden by the vault, no clips) and [clipEntriesList].
  void updateJournalEntriesList() {
    if (kDebugMode) {
      print('Called updateJournalEntriesList !!!');
    }
    // * Tombstones stay in the box but never reach the UI, search or export.
    final live = liveEntries(journalBox.values);
    // * Stubs that arrived (or changed) by sync while the vault is open.
    final toOpen = VaultEntries.reconcile(live);
    if (toOpen.isNotEmpty) {
      VaultEntries.openAll(toOpen).then((_) {
        if (!isClosed) updateJournalEntriesList();
      });
    }
    final List<JournalModel> entries = [
      for (final entry in live)
        if (entry.isVaultStub && VaultEntries.contains(entry.id!))
          VaultEntries.get(entry.id!)!
        else
          entry,
    ];
    entries.sort(compareEntriesNewestFirst);
    allJournalEntries.value = entries;
    journalEntriesList.value = [
      for (final entry in entries)
        if (!entry.hiddenByVault && !entry.isClip) entry,
    ];
    clipEntriesList.value = [
      for (final entry in entries)
        if (entry.isClip) entry,
    ];
    entryRevision.value++;
    // * Built from journalEntriesList, so labels and places of hidden
    // * entries stay out of the drawer.
    compiledJournalEntriesList.value = AppFunctions().compileJournalEntries();
    // * Covers new photos, zip imports and Drive restores: anything that
    // * lands in the box gets its thumbnail made off the scroll path.
    // * Not for vault entries: their thumbnails are made only when shown,
    // * and deleted on lock.
    AppFunctions().warmThumbnails(entries.where((e) => e.privacyLevel == 0));
    _scheduleSearchIndexRebuild();
    NotificationService.instance.scheduleReschedule();
    HomeWidgetSync.refresh();
  }

  /// Rebuilds the search index in the background. The editor saves while
  /// the user types, so rebuilds are debounced; the first one runs at once.
  void _scheduleSearchIndexRebuild() {
    _searchIndexDebounce?.cancel();
    _searchIndexDebounce = Timer(
      searchIndex.isEmpty ? Duration.zero : const Duration(milliseconds: 500),
      _rebuildSearchIndex,
    );
  }

  Future<void> _rebuildSearchIndex() async {
    final generation = ++_searchIndexGeneration;
    final sources = journalEntriesList.map(SearchSource.fromEntry).toList();
    try {
      final documents = await buildSearchIndexInBackground(sources);
      // * Drop the result if a newer rebuild started or we signed out.
      if (generation == _searchIndexGeneration && !isClosed) {
        searchIndex.value = documents;
        AiIndexer.instance.schedule();
      }
    } catch (e) {
      if (kDebugMode) {
        print('Search index rebuild failed: $e');
      }
    }
  }

  /// The `deleteEntry` function deletes an entry from a journal, including associated media files, and
  /// updates consecutive days with entries.
  ///
  /// Args:
  ///   id (String): The `deleteEntry` function takes a required parameter `id` of type `String`. This
  /// `id` is used to identify the entry that needs to be deleted from the journalEntriesList and
  /// journalBox.
  ///
  /// Returns:
  ///   The `deleteEntry` function returns a `Future<void>`.
  Future<void> deleteEntry({required String id}) async {
    // * A draft was never stored: drop it and delete its media.
    if (DraftEntries.take(id) != null) {
      await DraftEntries.discardMedia(id);
      return;
    }

    // * An opened vault entry: its plain and encrypted media go, and the
    // * stub becomes a tombstone.
    if (VaultEntries.contains(id)) {
      await VaultEntries.delete(id);
      _sync?.scheduleSoon();
      updateJournalEntriesList();
      AppFunctions().getConsecutiveDaysWithEntries(allJournalEntries);
      return;
    }

    // * Retrieve the entry to get the media lists
    final entry = journalBox.get(id);
    if (entry == null || entry.isDeleted) return;

    // * Iterate through images and delete them
    for (var imageName in entry.images ?? []) {
      await AppFunctions().deleteFile(name: imageName, type: Filetype.image);
    }

    // * Iterate through videos and delete them
    for (var videoName in entry.videos ?? []) {
      await AppFunctions().deleteFile(name: videoName, type: Filetype.video);
    }

    // * Iterate through audio files and delete them
    for (var audioName in entry.audio ?? []) {
      await AppFunctions().deleteFile(name: audioName, type: Filetype.audio);
    }

    // * Keep a tombstone instead of removing the record, so a restore or
    // * sync can't bring the entry back.
    entry.markDeleted(DateTime.now());
    await journalBox.put(id, entry);
    _sync?.scheduleSoon();

    updateJournalEntriesList();
    AppFunctions().getConsecutiveDaysWithEntries(allJournalEntries);

    return;
  }

  /// Deletes media files that no entry on this phone lists, in any account
  /// or open draft. See [deleteUnusedMediaFiles] for [olderThan] and [only].
  /// Never throws.
  Future<void> deleteUnusedMedia({
    DateTime? olderThan,
    Iterable<String>? only,
  }) async {
    try {
      final root = appData.value.directory;
      if (root == null || root.isEmpty || !journalBox.isOpen) return;
      final inUse = await mediaInUseOnPhone(
        File(journalBox.path!).parent,
        // * Opened vault entries list the plain copies decrypted for them.
        extra: [...DraftEntries.all, ...VaultEntries.all],
      );
      final deleted = await deleteUnusedMediaFiles(
        mediaRoot: Directory('$root/media'),
        inUse: inUse,
        olderThan: olderThan,
        only: only,
        onDeleted: (file) {
          if (file.parent.path.endsWith('/videos')) {
            AppFunctions().deleteVideoThumbnail(file.uri.pathSegments.last);
          }
        },
      );
      if (deleted > 0) debugPrint('Deleted $deleted unused media');
    } catch (e) {
      Analytics.logError(errorMessage: 'Unused media cleanup failed: $e');
    }
  }

  SyncService? get _sync =>
      Get.isRegistered<SyncService>() ? SyncService.instance : null;

  /// Drops tombstones older than [JournalModel.tombstoneLifetime]. With sync
  /// on, the sync engine does this instead, once every device has seen them.
  Future<void> purgeExpiredTombstones() async {
    if (_sync?.enabled ?? false) return;
    final expired = expiredTombstoneIds(journalBox.values, DateTime.now());
    if (expired.isNotEmpty) await journalBox.deleteAll(expired);
  }

  /// The `clear` function clears a journal box, updates the journal entries list, and retrieves the
  /// consecutive days with entries.
  Future<void> clear() async {
    await journalBox.clear();
    await LetGoLog.instance.clear();
    await StreakService.instance.clear();
    // * Update journalEntriesList after clearing
    updateJournalEntriesList();
    AppFunctions().getConsecutiveDaysWithEntries(allJournalEntries);
  }

  /// The function `saveEntriesToLocalStorage` saves journal entries to local storage, either as a
  /// single entry or a list of entries, and updates the consecutive days with entries if the storage is
  /// modified.
  ///
  /// Args:
  ///   entries (dynamic): The `entries` parameter in the `saveEntriesToLocalStorage` function can be
  /// either a single `JournalModel` object or a list of `JournalModel` objects. The function checks the
  /// type of `entries` and then saves them to local storage accordingly.
  ///
  /// Returns:
  ///   The function `saveEntriesToLocalStorage` is returning a `Future<void>`.
  Future<void> saveEntriesToLocalStorage(dynamic entries) async {
    int initialLength = allJournalEntries.length;
    bool bulkWrite = false;
    if (entries is JournalModel) {
      // * A tombstone is only ever written by deleteEntry.
      if (entries.isDeleted) return;
      // * Drafts stay in memory: no Hive, no sync, no streak.
      if (entries.id != null && DraftEntries.isDraft(entries.id!)) {
        DraftEntries.update(entries);
        return;
      }
      // * An opened vault entry is re-sealed into its stub.
      if (entries.id != null && VaultEntries.contains(entries.id!)) {
        await VaultEntries.save(entries);
        _sync?.scheduleSoon();
        return;
      }
      // * A vault entry saved after the vault locked (its text was sealed
      // * at lock): never write it in the clear.
      if (entries.inVault && entries.sealed == null) {
        debugPrint('Dropped a save of a vault entry while locked');
        return;
      }
      entries.updatedAt = DateTime.now();
      await journalBox.put(entries.id, entries);
      // * Sealed in a moment if the vault is open and nothing holds it.
      if (entries.waitingForVault) VaultService.instance.waitingEntrySaved();
    } else if (entries is List<JournalModel>) {
      // * Bulk writes come from imports and restores. They keep the
      // * `updatedAt` they arrived with so sync can compare them later.
      // * Upsert only. Clearing the box first meant that a crash or kill
      // * between clear() and putAll() lost every entry.
      final Map<String, JournalModel> entriesMap = {
        for (var entry in entries)
          if (entry.id != null) entry.id!: entry,
      };
      // * Vault entries in the clear come back waiting for the vault.
      for (final entry in entriesMap.values) {
        if (entry.inVault && entry.sealed == null) entry.privacyLevel = 1;
      }
      await journalBox.putAll(entriesMap);
      bulkWrite = true;
    } else {
      if (kDebugMode) {
        print('Invalid argument type');
      }
    }
    if (bulkWrite || allJournalEntries.length != initialLength) {
      updateJournalEntriesList();
      AppFunctions().getConsecutiveDaysWithEntries(allJournalEntries);
    }
    _sync?.scheduleSoon();
    return;
  }

  /// The function `removeMediaFromEntry` removes media files from an entry in Hive based on the
  /// provided media list.
  ///
  /// Args:
  ///   entryId (String): The `entryId` parameter is a required `String` that represents the unique
  /// identifier of the entry from which you want to remove media.
  ///   mediaList (List<Map<MediaType, String>>): The `mediaList` parameter is a list of maps where each
  /// map contains a `MediaType` key and a corresponding file name value. The `MediaType` enum is used
  /// to determine the type of media (image, video, or audio) that needs to be removed from the entry.
  ///
  /// Returns:
  ///   The `removeMediaFromEntry` function is returning a `Future<void>`.
  Future<void> removeMediaFromEntry({
    required String entryId,
    required List<Map<MediaType, String>> mediaList,
  }) async {
    final draft = DraftEntries.get(entryId);
    if (draft != null) {
      for (final media in mediaList) {
        for (final MapEntry(key: type, value: fileName) in media.entries) {
          await AppFunctions().deleteFile(
            name: fileName,
            type: Filetype.values.byName(type.name),
          );
          // * New lists: the model's defaults are unmodifiable.
          switch (type) {
            case MediaType.image:
              draft.images = [...?draft.images]..remove(fileName);
            case MediaType.video:
              draft.videos = [...?draft.videos]..remove(fileName);
            case MediaType.audio:
              draft.audio = [...?draft.audio]..remove(fileName);
          }
        }
      }
      DraftEntries.update(draft);
      return;
    }

    final opened = VaultEntries.get(entryId);
    if (opened != null) {
      for (final media in mediaList) {
        for (final MapEntry(key: type, value: fileName) in media.entries) {
          final kind = Filetype.values.byName(type.name);
          final file = vaultMediaFile(kind, fileName);
          if (file != null) await deleteMediaAndDerived(file, kind);
          switch (type) {
            case MediaType.image:
              opened.images = [...?opened.images]..remove(fileName);
            case MediaType.video:
              opened.videos = [...?opened.videos]..remove(fileName);
            case MediaType.audio:
              opened.audio = [...?opened.audio]..remove(fileName);
          }
        }
      }
      await VaultEntries.save(opened);
      _sync?.scheduleSoon();
      return;
    }

    // * Fetch the entry from Hive
    final entry = journalBox.get(entryId);
    if (entry != null) {
      // * Update the entry's media lists based on mediaList
      for (var media in mediaList) {
        media.forEach((type, fileName) async {
          switch (type) {
            case MediaType.image:
              AppFunctions().deleteFile(name: fileName, type: Filetype.image);
              entry.images?.remove(fileName);
              break;
            case MediaType.video:
              AppFunctions().deleteFile(name: fileName, type: Filetype.video);
              entry.videos?.remove(fileName);
              break;
            case MediaType.audio:
              AppFunctions().deleteFile(name: fileName, type: Filetype.audio);
              entry.audio?.remove(fileName);
              break;
          }
        });
      }
      // * Save the updated entry back to Hive
      entry.updatedAt = DateTime.now();
      await journalBox.put(entryId, entry);
      _sync?.scheduleSoon();
    } else {
      if (kDebugMode) {
        print('Entry with the provided ID does not exist in Hive.');
      }
      // * Handle the case where entry is not found
    }
    return;
  }

  Future<void> initializeCount() async {
    final AppDataController appDataController = Get.find<AppDataController>();
    // * Wait for AppDataController to complete its onInit
    await appDataController.onInitCompleter.future;

    // * Now call the function
    AppFunctions().getConsecutiveDaysWithEntries(allJournalEntries);
  }

  @override
  void onClose() {
    _boxSubscription?.cancel();
    _searchIndexDebounce?.cancel();
    searchIndex.clear();
    NotificationService.instance.cancelPlanned();
    journalBox.close();
    super.onClose();
  }
}

/// The `AppDataController` class in Dart manages app data, initializes values from a Hive box, updates
/// data and theme, and handles theme mode changes.
class AppDataController extends GetxController {
  final Completer<void> onInitCompleter = Completer<void>();
  @override
  Future<void> onInit() async {
    super.onInit();
    // * Initialize the observable with the current value from the Hive box
    appData.value = appDataBox.get('user_data') ?? AppData();
    Directory? directory = await AppFunctions().getDirectory(
      type: Filetype.doc,
      showDialog: false,
    );

    // * Set the initial theme
    updateTheme();

    // * Set up a listener to update the observable whenever the Hive box changes
    appDataBox.listenable().addListener(() {
      publishAppData(appDataBox.get('user_data') ?? AppData());
      // * Update the theme whenever the user data changes
      updateTheme();
    });
    AppData initialData = appDataBox.get('user_data') ?? AppData();
    initialData.directory = directory?.path ?? '';
    // * These flags are persisted, so a backup/restore killed mid-run would
    // * otherwise block every future backup and restore.
    initialData.performingBackup = false;
    initialData.performingRestore = false;
    appDataBox.put('user_data', initialData);
    onInitCompleter.complete();
  }

  /// The function `updateData` updates the 'user_data' in the appDataBox with the provided newData
  /// asynchronously.
  ///
  /// Args:
  ///   newData (AppData): The `newData` parameter in the `updateData` function represents the updated
  /// application data that you want to store in the appDataBox under the key 'user_data'. This
  /// parameter should be an instance of the `AppData` class.
  void updateData(AppData newData) async {
    await appDataBox.put('user_data', newData);
    appData.refresh();
  }

  /// The function `updateTheme` updates the theme of the app to the system theme if in debug mode and
  /// stores new app data if provided.
  ///
  /// Args:
  ///   newData (AppData): The `newData` parameter is an optional parameter of type `AppData`. It is used
  /// to update the theme data in the `updateTheme` function. If `newData` is provided, it will be stored
  /// in the `appDataBox` using the key `'user_data'`.
  ///
  /// Returns:
  ///   The `updateTheme` function is returning a `Future<void>`.
  Future<void> updateTheme({AppData? newData}) async {
    if (newData != null) {
      await appDataBox.put('user_data', newData);
    }
    if (kDebugMode) {
      print('Called change theme!!!');
    }
    final settings = ThemeSettings.fromAppData(
      appDataBox.get('user_data') ?? AppData(),
    );
    themeSettings.value = settings;
    // * GetMaterialApp prefers Get's own theme mode over its themeMode
    // * argument, so keep the two in step.
    Get.changeThemeMode(settings.mode);
    return;
  }
}

/// Publishes [next] as the app data. Settings change the object in place
/// and the box hands that same object back, which a plain assignment would
/// treat as no change, so listeners (Home's daily prompt card) are always
/// told.
void publishAppData(AppData next) {
  appData.value = next;
  appData.refresh();
}
