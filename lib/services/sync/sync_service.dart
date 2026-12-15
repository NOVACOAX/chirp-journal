import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/services/ai/personas.dart';
import 'package:chirp_journal/services/vault/vault_key_record.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/models/user_model.dart';
import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/drive_account.dart';
import 'package:chirp_journal/services/drive_client.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/let_go_log.dart';
import 'package:chirp_journal/services/streak_service.dart';
import 'package:chirp_journal/services/sync/device_identity.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/sync/server_client.dart';
import 'package:chirp_journal/services/sync/server_sync_backend.dart';
import 'package:chirp_journal/services/sync/sync_backend.dart';
import 'package:chirp_journal/services/sync/sync_engine.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

/// A place the journal syncs to. A journal can sync to any of them, or all.
enum SyncTarget {
  drive('Google Drive'),
  server('Your server');

  const SyncTarget(this.label);
  final String label;
}

/// How the last sync with one target went.
class SyncTargetStatus {
  SyncTargetStatus({this.lastSyncAt, this.error, this.failures = const []});

  final DateTime? lastSyncAt;

  /// Why the last run stopped, or null when it finished.
  final String? error;

  /// Media files that didn't transfer in the last finished run.
  final List<({String name, String reason})> failures;
}

/// Keeps the journal in sync while the app is open: when the journal
/// opens, when the app comes back to the front, a few seconds after each
/// change, and every 15 minutes.
class SyncService extends GetxService with WidgetsBindingObserver {
  static SyncService get instance => Get.find();

  static const _debounce = Duration(seconds: 5);
  static const _interval = Duration(minutes: 15);
  static const _resumeGap = Duration(minutes: 1);
  static const _deviceIdKey = 'sync_device_id';
  static const _retiredIdsKey = 'sync_retired_device_ids';

  static const _secure = FlutterSecureStorage();
  static String _serverKey(String uid) => 'chirp_server_session_$uid';

  final syncing = false.obs;

  /// The self-hosted server this account syncs with, if any.
  final serverSession = Rxn<ServerSession>();
  final status = <SyncTarget, SyncTargetStatus>{}.obs;

  /// Goes up each time sync downloads media files, so widgets that found a
  /// file missing (it was still downloading) can try again.
  final mediaVersion = 0.obs;

  Timer? _debounceTimer;
  Timer? _periodic;
  bool _running = false;
  bool _again = false;
  DateTime? _lastStart;
  Box<dynamic>? _stateBox;

  /// [journalOpened] still loading the server session: whether sync is on
  /// isn't known yet.
  Future<void>? _opening;

  /// A run has finished since the journal opened or the app came back.
  bool _ranSinceOpen = false;
  Completer<void>? _settle;
  String? _stateBoxUser;

  List<SyncTarget> get enabledTargets => [
    if (userData.value.driveBackup) SyncTarget.drive,
    if (serverSession.value != null) SyncTarget.server,
  ];

  bool get enabled => enabledTargets.isNotEmpty;

  @override
  void onInit() {
    super.onInit();
    WidgetsBinding.instance.addObserver(this);
    ever<UserModel>(userData, (_) => _onSettingsChanged());
  }

  @override
  void onClose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounceTimer?.cancel();
    _periodic?.cancel();
    super.onClose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final last = _lastStart;
      if (last == null || DateTime.now().difference(last) > _resumeGap) {
        // * A new session: [settled] waits for this run.
        _ranSinceOpen = false;
        syncNow();
      }
      _startTimer();
    } else if (state == AppLifecycleState.paused) {
      _periodic?.cancel();
      // * Send what was just written before the phone suspends the app.
      if (_debounceTimer?.isActive ?? false) {
        _debounceTimer!.cancel();
        syncNow();
      }
    }
  }

  /// The journal box for the signed-in user is open.
  Future<void> journalOpened() {
    _ranSinceOpen = false;
    final opening = _opening = _openJournal();
    return opening.whenComplete(() {
      if (_opening == opening) _opening = null;
      _maybeSettle();
    });
  }

  Future<void> _openJournal() async {
    _loadStatus();
    await _loadServerSession();
    _onSettingsChanged();
  }

  bool get _isSettled =>
      _opening == null &&
      _settingsLoaded &&
      (!enabled || (_ranSinceOpen && !_running));

  /// A Chirp account's Drive setting comes with its Firestore doc, which
  /// may land after the journal opens: until then "off" isn't known.
  bool get _settingsLoaded =>
      userData.value.id != null ||
      !Get.isRegistered<AccountService>() ||
      !AccountService.instance.isFirebase;

  /// Completes once this session's first sync is done, so a day written on
  /// another phone is here before the streak is checked: at once when sync
  /// is off, else when the first run since [journalOpened] (or since the
  /// app came back) has finished and none is running, or at [timeout].
  Future<void> settled({Duration timeout = const Duration(seconds: 15)}) {
    if (_isSettled) return Future<void>.value();
    final waiter = _settle ??= Completer<void>();
    return waiter.future.timeout(timeout, onTimeout: () {});
  }

  void _maybeSettle() {
    if (!_isSettled) return;
    _settle?.complete();
    _settle = null;
  }

  Future<void> _loadServerSession() async {
    final uid = userData.value.id ?? AccountService.instance.uid;
    if (uid == null) return;
    serverSession.value = await readSession(uid);
  }

  /// The server session stored for the account [uid], if any.
  static Future<ServerSession?> readSession(String uid) async {
    try {
      final raw = await _secure.read(key: _serverKey(uid));
      return raw == null ? null : ServerSession.fromJson(jsonDecode(raw));
    } catch (e) {
      if (kDebugMode) print('Could not read the server session: $e');
      return null;
    }
  }

  static Future<void> writeSession(String uid, ServerSession session) =>
      _secure.write(key: _serverKey(uid), value: jsonEncode(session.toJson()));

  static Future<void> deleteSession(String uid) =>
      _secure.delete(key: _serverKey(uid));

  /// The same server account got a new token or password keys.
  Future<void> sessionUpdated(String uid, ServerSession session) async {
    await writeSession(uid, session);
    if ((userData.value.id ?? AccountService.instance.uid) == uid) {
      final isNew = serverSession.value == null;
      serverSession.value = session;
      if (isNew) {
        _onSettingsChanged();
        scheduleSoon();
      }
    }
  }

  /// Starts syncing with the server [session] signed in to.
  Future<void> connectServer(ServerSession session) async {
    final uid = userData.value.id;
    if (uid == null) return;
    final previous = serverSession.value;
    // * Another server or account: its cursor and marks don't apply.
    if (previous == null ||
        previous.url != session.url ||
        previous.username.toLowerCase() != session.username.toLowerCase()) {
      await forget(SyncTarget.server);
    }
    await writeSession(uid, session);
    serverSession.value = session;
    _onSettingsChanged();
    // * So other phones signed in to this Chirp account find the server.
    if (AccountService.instance.isFirebase) {
      unawaited(AccountService.instance.rememberServer(uid, session));
    }
  }

  /// Stops syncing with the server and signs this phone out of it. The
  /// journal on this phone and on the server stays as it is.
  Future<void> disconnectServer() async {
    final uid = userData.value.id;
    final session = serverSession.value;
    serverSession.value = null;
    if (uid != null) await deleteSession(uid);
    await forget(SyncTarget.server);
    if (uid != null && AccountService.instance.isFirebase) {
      unawaited(AccountService.instance.forgetServer(uid));
    }
    if (session != null) {
      final client = ServerClient(session.url, token: session.token);
      try {
        await client.logout().timeout(const Duration(seconds: 10));
      } catch (_) {
        // * Offline: the session just stays unused on the server.
      } finally {
        client.close();
      }
    }
  }

  /// The user signed out: forget everything about the last account.
  Future<void> signedOut() async {
    // * Drive's folder belongs to the Google account: the next Chirp account
    // * must choose one itself.
    await signOutOfDrive();
    _debounceTimer?.cancel();
    _periodic?.cancel();
    status.clear();
    serverSession.value = null;
    _opening = null;
    _ranSinceOpen = false;
    // * Nobody is waiting for this account's sync any more.
    _settle?.complete();
    _settle = null;
    await _stateBox?.close();
    _stateBox = null;
    _stateBoxUser = null;
  }

  void _onSettingsChanged() {
    if (!enabled) {
      _periodic?.cancel();
      // * The settings are in, or sync was switched off: nobody needs to
      // * wait for a run.
      _maybeSettle();
      return;
    }
    _startTimer();
    syncNow();
    _maybeSettle();
  }

  void _startTimer() {
    if (!enabled) return;
    _periodic?.cancel();
    _periodic = Timer.periodic(_interval, (_) => syncNow());
  }

  /// The journal changed on this phone: sync shortly.
  void scheduleSoon() {
    if (!enabled) return;
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounce, syncNow);
  }

  /// Syncs every enabled target now. With [interactive], Google may show
  /// its sign-in screen. Returns once done, or at once if a run is already
  /// going (that run then goes again when it ends).
  Future<void> syncNow({bool interactive = false}) async {
    _debounceTimer?.cancel();
    if (!Get.isRegistered<JournalEntriesController>()) return;
    final uid = userData.value.id;
    if (uid == null || !enabled) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    syncing.value = true;
    _lastStart = DateTime.now();
    try {
      final box = await _openState(uid);
      final deviceId = this.deviceId;
      for (final target in enabledTargets) {
        await _syncTarget(target, box, deviceId, interactive);
        // * Signed out or switched account meanwhile.
        if (userData.value.id != uid) return;
      }
    } finally {
      _running = false;
      _ranSinceOpen = true;
      syncing.value = false;
      if (_again) {
        _again = false;
        scheduleSoon();
      }
      _maybeSettle();
    }
  }

  Future<void> _syncTarget(
    SyncTarget target,
    Box<dynamic> box,
    String deviceId,
    bool interactive,
  ) async {
    final previous = status[target];
    SyncBackend? backend;
    final uid = userData.value.id;
    if (uid == null) return; // * Signed out meanwhile.
    try {
      backend = await openBackend(target, uid, interactive);
      final engine = SyncEngine(
        backend: backend,
        entries: _HiveEntryStore(),
        media: _AppMediaStore(),
        state: PrefixedSyncStateStore(_HiveStateStore(box), '${target.name}/'),
        hashes: PrefixedSyncStateStore(_HiveStateStore(box), 'hash/'),
        deviceId: deviceId,
        deviceName: deviceName,
        retiredDeviceIds: _retiredDeviceIds,
        // * Only this account's log: left out if it isn't open.
        letGo: LetGoLog.instance.uid == uid ? LetGoSyncStore(uid) : null,
        badges: StreakService.instance.uid == uid ? BadgeSyncStore(uid) : null,
        people: PersonaStore.instance.uid == uid ? PeopleSyncStore(uid) : null,
        vaultKey: VaultService.instance.uid == uid
            ? VaultKeySyncStore(uid)
            : null,
      );
      if (backend is ServerSyncBackend) await _claimSession(backend.client);
      final lockFlagsKey = '${SyncTarget.server.name}/lockFlagsSent';
      final sendLockFlags =
          backend is ServerSyncBackend &&
          box.get(lockFlagsKey) != true &&
          (await backend.client.info()).hidesLockedRecords;
      final report = await engine.run(
        resend: sendLockFlags ? _lockedEntryIds() : const [],
      );
      if (sendLockFlags) await box.put(lockFlagsKey, true);
      status[target] = SyncTargetStatus(
        lastSyncAt: _lastSync(box, target),
        failures: report.failures,
      );
    } catch (e) {
      final message = _describe(e);
      if (kDebugMode) print('Sync with ${target.label} failed: $e');
      if (e is! DriveUnavailable &&
          e is! SocketException &&
          e is! ServerSignedOut &&
          e is! http.ClientException) {
        Analytics.logError(errorMessage: 'Sync ${target.name} failed: $e');
      }
      status[target] = SyncTargetStatus(
        lastSyncAt: previous?.lastSyncAt ?? _lastSync(box, target),
        error: message,
        failures: previous?.failures ?? const [],
      );
    } finally {
      await backend?.close();
    }
  }

  /// Entries locked before the server could hide them from API keys went up
  /// without the flag. Once the server can, they are pushed again with it
  /// (`lockFlagsSent` sits under the target's prefix, so [forget] clears it).
  List<String> _lockedEntryIds() => [
    for (final entry in journalBox.values)
      if (entry.privacyLevel > 0 && entry.id != null) entry.id!,
  ];

  /// The backend for [target]. Tests give their own.
  @protected
  @visibleForTesting
  Future<SyncBackend> openBackend(
    SyncTarget target,
    String uid,
    bool interactive,
  ) async {
    if (target == SyncTarget.drive) {
      return openDriveBackend(uid, interactive: interactive);
    }
    final session = serverSession.value;
    if (session == null) throw ServerSignedOut();
    return ServerSyncBackend(
      ServerClient(session.url, token: session.token),
      await JournalCipher.fromJournalKey(session.journalKey),
      tempDir: Directory('${(await getTemporaryDirectory()).path}/sync'),
    );
  }

  String _describe(Object e) {
    if (e is DriveUnavailable) return e.message;
    if (e is DriveHttpException ||
        e is DriveIntegrityException ||
        e is SocketException ||
        e is TimeoutException) {
      return describeDriveError(e);
    }
    if (e is SyncFileException) return e.reason;
    if (e is ServerSignedOut) return e.toString();
    if (e is ServerException) return e.message;
    if (e is http.ClientException) return 'No connection to your server.';
    return 'Sync failed: $e';
  }

  // ── Bookkeeping ──────────────────────────────────────────────────────────

  Future<Box<dynamic>> _openState(String uid) async {
    final box = _stateBox;
    if (box != null && box.isOpen && _stateBoxUser == uid) return box;
    await box?.close();
    _stateBoxUser = uid;
    return _stateBox = await Hive.openBox<dynamic>('sync_state_$uid');
  }

  void _loadStatus() {
    final uid = userData.value.id;
    if (uid == null) return;
    _openState(uid).then((box) {
      for (final target in SyncTarget.values) {
        final last = _lastSync(box, target);
        if (last != null && status[target] == null) {
          status[target] = SyncTargetStatus(lastSyncAt: last);
        }
      }
    });
  }

  DateTime? _lastSync(Box<dynamic> box, SyncTarget target) {
    final ms = box.get('${target.name}/${SyncEngine.lastSyncKey}');
    return ms is int ? DateTime.fromMillisecondsSinceEpoch(ms) : null;
  }

  /// Forgets a target's cursor and marks, so the next sync compares every
  /// entry again. Used when a target is turned off.
  Future<void> forget(SyncTarget target) async {
    final uid = userData.value.id;
    if (uid == null) return;
    final box = await _openState(uid);
    final prefix = '${target.name}/';
    await box.deleteAll(box.keys.where((k) => '$k'.startsWith(prefix)));
    status.remove(target);
  }

  /// Ties the server session to this install once, so the server ends
  /// sessions this install left behind (reinstalls, older sign-ins).
  Future<void> _claimSession(ServerClient client) async {
    final session = serverSession.value;
    final uid = userData.value.id;
    if (session == null || uid == null || session.deviceId == deviceId) return;
    try {
      if (!await client.claimSession(deviceId, deviceName)) return;
    } on ServerException {
      return; // * Try again next sync.
    }
    // * Signed out or signed in again meanwhile.
    if (serverSession.value?.token != session.token) return;
    final claimed = session.copyWith(deviceId: deviceId);
    await writeSession(uid, claimed);
    serverSession.value = claimed;
  }

  String? _deviceIdCache;

  /// This app install's id: other devices and the server know it by this.
  /// It survives a reinstall where the platform allows, and the debug app
  /// has its own.
  String get deviceId {
    if (_deviceIdCache case final id?) return id;
    final storage = GetStorage();
    final stored = storage.read<String>(_deviceIdKey);
    final stable = installDeviceId(
      platformId: clientInformation?.deviceId,
      appId: clientInformation?.applicationId,
    );
    final id = stable ?? stored ?? newDeviceId();
    if (id != stored) {
      // * Earlier versions picked a random id. Other devices still list
      // * it, so it is removed on the next sync.
      if (stored != null) {
        storage.write(_retiredIdsKey, [..._retiredDeviceIds, stored]);
      }
      storage.write(_deviceIdKey, id);
    }
    return _deviceIdCache = id;
  }

  List<String> get _retiredDeviceIds => [
    ...?GetStorage().read<List<dynamic>>(_retiredIdsKey)?.whereType<String>(),
  ];

  /// What other devices and the server call this one. The debug app says
  /// so, as it can sit next to the store app on the same phone.
  String get deviceName {
    var name = clientInformation?.deviceName;
    if (name == null || name.isEmpty || name == 'unknown_device_name') {
      name = Platform.operatingSystem;
    }
    return deviceLabel(
      name,
      debug: isDebugApp(
        debugBuild: kDebugMode,
        appId: clientInformation?.applicationId,
      ),
    );
  }
}

/// The signed-in user's journal box.
class _HiveEntryStore implements SyncEntryStore {
  @override
  JournalModel? get(String id) => journalBox.get(id);

  @override
  List<JournalModel> get all => journalBox.values.toList();

  @override
  Future<void> putAll(List<JournalModel> entries) async {
    await journalBox.putAll({for (final e in entries) e.id!: e});
    _refresh();
  }

  @override
  Future<void> deleteAll(List<String> ids) => journalBox.deleteAll(ids);

  @override
  void mediaChanged() {
    if (Get.isRegistered<SyncService>()) {
      SyncService.instance.mediaVersion.value++;
    }
    _refresh();
  }

  void _refresh() {
    if (!Get.isRegistered<JournalEntriesController>()) return;
    final controller = JournalEntriesController.instance;
    controller.updateJournalEntriesList();
    AppFunctions().getConsecutiveDaysWithEntries(allJournalEntries);
    // * What another phone's writing reached is never celebrated here.
    StreakService.instance.syncLanded();
  }
}

/// Account [uid]'s let-go log. Reads nothing and writes nothing once
/// another account's log is open, so a run that outlasts a sign-out and a
/// new sign-in can't mix the two.
@visibleForTesting
class LetGoSyncStore implements SyncLetGoStore {
  LetGoSyncStore(this.uid);

  final String uid;

  bool get _open => LetGoLog.instance.uid == uid;

  @override
  Set<int> read() => _open ? LetGoLog.instance.times.toSet() : <int>{};

  @override
  Future<void> write(Set<int> times) async {
    if (!_open) return;
    if (await LetGoLog.instance.merge(times)) {
      StreakService.instance.syncLanded();
    }
  }
}

/// Account [uid]'s earned badges, guarded like [LetGoSyncStore]. Ones that
/// arrive by sync don't ask for another sync.
@visibleForTesting
class BadgeSyncStore implements SyncBadgeStore {
  BadgeSyncStore(this.uid);

  final String uid;

  bool get _open => StreakService.instance.uid == uid;

  @override
  Map<String, int> read() =>
      _open ? Map.of(StreakService.instance.earned) : <String, int>{};

  @override
  Future<void> write(Map<String, int> earned) async {
    if (!_open) return;
    await StreakService.instance.mergeEarned(earned, scheduleSync: false);
  }
}

/// Account [uid]'s people pages ([PersonaStore]), guarded like
/// [LetGoSyncStore]. Changes that arrive by sync don't ask for another.
@visibleForTesting
class PeopleSyncStore implements SyncPeopleStore {
  PeopleSyncStore(this.uid);

  final String uid;

  bool get _open => PersonaStore.instance.uid == uid;

  @override
  PeopleRecords read() => _open ? PersonaStore.instance.records : {};

  @override
  Future<void> write(PeopleRecords merged) async {
    if (!_open) return;
    await PersonaStore.instance.writeRecords(merged);
  }
}

/// Account [uid]'s vault-key record, kept by [VaultService] (Hive box
/// `vault_<uid>`). Guarded like [LetGoSyncStore].
@visibleForTesting
class VaultKeySyncStore implements SyncVaultKeyStore {
  VaultKeySyncStore(this.uid);

  final String uid;

  bool get _open => VaultService.instance.uid == uid;

  @override
  VaultKeyRecord? read() => _open ? VaultService.instance.record : null;

  @override
  Future<void> write(VaultKeyRecord record) async {
    if (!_open) return;
    await VaultService.instance.adoptRecord(record);
  }
}

/// The app's media folders, as [AppFunctions.saveFile] lays them out.
class _AppMediaStore implements SyncMediaStore {
  @override
  File file(String name, SyncMediaKind kind) {
    final root = appData.value.directory;
    if (root == null || root.isEmpty) {
      throw const FileSystemException('No media folder on this phone');
    }
    final folder = switch (kind) {
      SyncMediaKind.image => 'images',
      SyncMediaKind.video => 'videos',
      SyncMediaKind.audio => 'audio',
    };
    return File('$root/media/$folder/$name');
  }
}

/// Hive keys must be ASCII and at most 255 characters. Other keys (media
/// names can be anything) are stored under a hash of the key, with the key
/// kept next to the value.
class _HiveStateStore implements SyncStateStore {
  _HiveStateStore(this.box);

  final Box<dynamic> box;

  static const _wrapped = 'wrapped/';

  static bool _plain(String key) =>
      key.length <= 255 &&
      !key.startsWith(_wrapped) &&
      key.codeUnits.every((c) => c < 128);

  static String _hiveKey(String key) =>
      _plain(key) ? key : '$_wrapped${sha1.convert(utf8.encode(key))}';

  @override
  Object? read(String key) {
    final value = box.get(_hiveKey(key));
    if (_plain(key)) return value;
    return value is Map && value['k'] == key ? value['v'] : null;
  }

  @override
  Future<void> write(String key, Object? value) {
    final hiveKey = _hiveKey(key);
    if (value == null) return box.delete(hiveKey);
    return box.put(hiveKey, _plain(key) ? value : {'k': key, 'v': value});
  }

  @override
  Iterable<String> get keys sync* {
    for (final key in box.keys.cast<String>()) {
      if (!key.startsWith(_wrapped)) {
        yield key;
        continue;
      }
      final value = box.get(key);
      if (value is Map && value['k'] is String) yield value['k'] as String;
    }
  }
}
