import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/services/ai/ai_index.dart';
import 'package:chirp_journal/services/ai/ai_indexer.dart';
import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/media_cleanup.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/services/vault/pin_throttle.dart';
import 'package:chirp_journal/services/vault/vault_biometric.dart';
import 'package:chirp_journal/services/vault/vault_crypto.dart' as vc;
import 'package:chirp_journal/services/vault/vault_entries.dart';
import 'package:chirp_journal/services/vault/vault_key_record.dart';
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/services/vault/vault_stub.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum VaultState { none, locked, unlocked }

enum UnlockResult { ok, wrong, waiting }

/// An editor showing an entry. The vault saves and closes the ones showing
/// vault entries before it locks.
class VaultEditor {
  VaultEditor(this.id, {required this.flush, required this.close});

  final String id;

  /// Saves what the editor shows now.
  final void Function() flush;

  /// Closes the editor (pops its route or clears the two-pane selection).
  final void Function() close;
}

/// The vault for the signed-in account: its key record, the PIN and
/// recovery code, locking and unlocking. The vault key is only ever in
/// memory, and only while unlocked. Nothing here asks the phone for its
/// PIN or a biometric.
class VaultService with WidgetsBindingObserver {
  VaultService() {
    // * Hide the app's recents picture whenever the vault is open.
    ever<VaultState>(
      state,
      (s) => VaultBiometric.setSecure(s == VaultState.unlocked),
    );
  }

  static VaultService _instance = VaultService();
  static VaultService get instance => _instance;
  @visibleForTesting
  static set instance(VaultService service) => _instance = service;

  static String boxName(String uid) => 'vault_$uid';
  static const _recordKey = 'record';
  static const _retiredKey = 'retired';
  static const _secure = FlutterSecureStorage();

  /// Where "now" comes from. Tests set it.
  DateTime Function() clock = DateTime.now;

  /// Starts the idle timer. Tests replace it.
  Timer Function(Duration, void Function()) startTimer = Timer.new;

  /// PBKDF2 rounds for new PIN wraps. Tests lower it.
  int pinIterations = vc.vaultPinIterations;

  final Rx<VaultState> state = VaultState.none.obs;

  Box<dynamic>? _box;
  String? _uid;
  VaultKeyRecord? _record;
  List<int>? _key;
  int _fails = 0;
  DateTime? _until;
  Timer? _idle;
  DateTime? _leftAt;
  bool _observing = false;
  Future<void>? _locking;
  Timer? _sealSoon;

  final List<VaultEditor> _editors = [];
  final Set<String> _held = {};

  String? get uid => _uid;
  VaultKeyRecord? get record => _record;
  bool get isUnlocked => state.value == VaultState.unlocked;

  /// Ids of entries open in an editor.
  Set<String> get openEditors => {for (final e in _editors) e.id};

  void addEditor(VaultEditor editor) => _editors.add(editor);
  void removeEditor(VaultEditor editor) => _editors.remove(editor);

  /// Keeps waiting entry [id] out of [sealWaitingNow] while the tea
  /// question about it is open.
  void hold(String id) => _held.add(id);
  void release(String id) => _held.remove(id);

  @visibleForTesting
  bool isHeld(String id) => _held.contains(id);

  /// How long until a PIN is accepted again.
  Duration get waitLeft {
    final until = _until;
    if (until == null) return Duration.zero;
    final left = until.difference(clock());
    return left.isNegative ? Duration.zero : left;
  }

  /// Retired vaults: this phone's vault lost to an earlier one made on
  /// another phone. Their stubs move in once their PIN is given.
  bool get hasRetired => (_box?.get(_retiredKey) as List?)?.isNotEmpty ?? false;

  // ---------------------------------------------------------------- account

  /// Opens account [uid]'s vault (locked), locking and closing any other.
  Future<void> open(String uid) async {
    if (_uid == uid && (_box?.isOpen ?? false)) return;
    await close();
    final box = await Hive.openBox<dynamic>(boxName(uid));
    _box = box;
    _uid = uid;
    DecryptedMedia.useAccount(uid);
    _record = VaultKeyRecord.fromJson(box.get(_recordKey));
    state.value = _record == null ? VaultState.none : VaultState.locked;
    await _readThrottle();
    await _readFingerprint();
    if (!_observing) {
      _observing = true;
      WidgetsBinding.instance.addObserver(this);
    }
  }

  /// Sign-out or another account: locks, then forgets the account.
  Future<void> close() async {
    await lock();
    // * Sign-out: this phone's fingerprint copy of the key goes too.
    final uid = _uid;
    if (uid != null) await _dropFingerprint(uid);
    final box = _box;
    _box = null;
    _uid = null;
    _record = null;
    _fails = 0;
    _until = null;
    _held.clear();
    _sealSoon?.cancel();
    state.value = VaultState.none;
    await box?.close();
  }

  // ------------------------------------------------------------ set up/open

  /// Makes the vault with [pin] and opens it. Returns the recovery code,
  /// to be shown once.
  Future<String> setUp(String pin) async {
    if (state.value != VaultState.none || _box == null) {
      throw StateError('A vault already exists');
    }
    if (!vc.isValidPin(pin)) throw ArgumentError('Not a vault PIN');
    final key = vc.newVaultKey();
    final code = vc.newRecoveryCode();
    final wrapped = await vc.wrapWithPin(key, pin, iterations: pinIterations);
    final now = clock().toUtc();
    final record = VaultKeyRecord(
      vaultId: _newVaultId(),
      createdAt: now,
      updatedAt: now,
      pinSalt: wrapped.salt,
      pinIterations: wrapped.iterations,
      pinWrapped: wrapped.wrapped,
      recoveryWrapped: await vc.wrapWithRecovery(
        key,
        vc.parseRecoveryCode(code)!,
      ),
    );
    await _saveRecord(record);
    await _openWith(key);
    _scheduleSync();
    return code;
  }

  String _newVaultId() =>
      randomBytes(12).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  Future<UnlockResult> unlockWithPin(String pin) async {
    final record = _record;
    if (record == null) return UnlockResult.wrong;
    if (state.value == VaultState.unlocked) return UnlockResult.ok;
    if (waitLeft > Duration.zero) return UnlockResult.waiting;
    if (!vc.isValidPin(pin)) return UnlockResult.wrong;
    final key = await vc.unwrapWithPin(
      pin,
      record.pinSalt,
      record.pinIterations,
      record.pinWrapped,
    );
    if (key == null) {
      await _failed();
      return UnlockResult.wrong;
    }
    await _resetThrottle();
    await _openWith(key);
    return UnlockResult.ok;
  }

  // ----------------------------------------------------------- fingerprint

  /// Whether this phone opens the vault with a fingerprint or face.
  final RxBool fingerprintOn = false.obs;

  String _bioKey(String uid) => 'vault_bio_on_$uid';

  Future<void> _readFingerprint() async {
    final uid = _uid;
    if (uid == null) return;
    final prefs = await SharedPreferences.getInstance();
    final vaultId = prefs.getString(_bioKey(uid));
    if (vaultId == null) {
      fingerprintOn.value = false;
    } else if (vaultId != _record?.vaultId) {
      // * A copy of a key that is no longer this account's vault.
      await _dropFingerprint(uid);
    } else {
      fingerprintOn.value = await VaultBiometric.available();
    }
  }

  /// Turns on fingerprint unlock after checking [pin] (with the same waits
  /// as unlock). False when [pin] is wrong or the prompt was cancelled.
  Future<bool> enableFingerprint(String pin) async {
    final record = _record, uid = _uid;
    if (record == null || uid == null) return false;
    final key = await _checkPin(record, pin);
    if (key == null) return false;
    if (!await VaultBiometric.enable(uid, key)) return false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_bioKey(uid), record.vaultId);
    fingerprintOn.value = true;
    return true;
  }

  Future<void> disableFingerprint() async {
    final uid = _uid;
    if (uid != null) await _dropFingerprint(uid);
  }

  Future<void> _dropFingerprint(String uid) async {
    fingerprintOn.value = false;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_bioKey(uid));
    await VaultBiometric.disable(uid);
  }

  /// Opens with the fingerprint copy of the key. A destroyed copy (a new
  /// fingerprint was added) turns the switch off; the PIN still works.
  Future<UnlockResult> unlockWithFingerprint() async {
    final record = _record, uid = _uid;
    if (record == null || uid == null || !fingerprintOn.value) {
      return UnlockResult.wrong;
    }
    if (state.value == VaultState.unlocked) return UnlockResult.ok;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(_bioKey(uid)) != record.vaultId) {
      await _dropFingerprint(uid);
      return UnlockResult.wrong;
    }
    try {
      final key = await VaultBiometric.unlock(uid);
      if (key == null || state.value == VaultState.unlocked) {
        return key == null ? UnlockResult.wrong : UnlockResult.ok;
      }
      await _openWith(key);
      return UnlockResult.ok;
    } on VaultBiometricInvalidated {
      await _dropFingerprint(uid);
      return UnlockResult.wrong;
    }
  }

  /// Opens with the recovery [code] and sets [newPin].
  Future<UnlockResult> unlockWithRecovery(String code, String newPin) async {
    final record = _record;
    final bytes = vc.parseRecoveryCode(code);
    if (record == null || bytes == null) return UnlockResult.wrong;
    if (!vc.isValidPin(newPin)) throw ArgumentError('Not a vault PIN');
    final key = await vc.unwrapWithRecovery(bytes, record.recoveryWrapped);
    if (key == null) return UnlockResult.wrong;
    await _rewrapPin(record, key, newPin);
    await _resetThrottle();
    if (state.value != VaultState.unlocked) await _openWith(key);
    return UnlockResult.ok;
  }

  /// Opens with the vault key itself (the fingerprint path).
  Future<void> unlockWithKey(List<int> key) async {
    if (_record == null || state.value == VaultState.unlocked) return;
    await _openWith(key);
  }

  /// Changes the PIN. [oldPin] is checked with the same waits as unlock.
  Future<UnlockResult> changePin(String oldPin, String newPin) async {
    final record = _record;
    if (record == null) return UnlockResult.wrong;
    if (!vc.isValidPin(newPin)) throw ArgumentError('Not a vault PIN');
    final key = await _checkPin(record, oldPin);
    if (key == null) {
      return waitLeft > Duration.zero
          ? UnlockResult.waiting
          : UnlockResult.wrong;
    }
    await _rewrapPin(record, key, newPin);
    return UnlockResult.ok;
  }

  /// A new recovery code, after checking [pin]. Null when [pin] is wrong
  /// or a wait is running. The old code stops working.
  Future<String?> newRecoveryCode(String pin) async {
    final record = _record;
    if (record == null) return null;
    final key = await _checkPin(record, pin);
    if (key == null) return null;
    final code = vc.newRecoveryCode();
    record
      ..recoveryWrapped = await vc.wrapWithRecovery(
        key,
        vc.parseRecoveryCode(code)!,
      )
      ..updatedAt = clock().toUtc();
    await _saveRecord(record);
    _scheduleSync();
    return code;
  }

  Future<List<int>?> _checkPin(VaultKeyRecord record, String pin) async {
    if (waitLeft > Duration.zero || !vc.isValidPin(pin)) return null;
    final key = await vc.unwrapWithPin(
      pin,
      record.pinSalt,
      record.pinIterations,
      record.pinWrapped,
    );
    if (key == null) {
      await _failed();
    } else {
      await _resetThrottle();
    }
    return key;
  }

  Future<void> _rewrapPin(
    VaultKeyRecord record,
    List<int> key,
    String pin,
  ) async {
    final wrapped = await vc.wrapWithPin(key, pin, iterations: pinIterations);
    record
      ..pinSalt = wrapped.salt
      ..pinIterations = wrapped.iterations
      ..pinWrapped = wrapped.wrapped
      ..updatedAt = clock().toUtc();
    await _saveRecord(record);
    _scheduleSync();
  }

  Future<void> _openWith(List<int> key) async {
    final record = _record!;
    final cipher = await JournalCipher.fromJournalKey(key);
    _key = key;
    VaultEntries.open(cipher, record.vaultId);
    state.value = VaultState.unlocked;
    if (journalBox.isOpen) await VaultEntries.openAll(journalBox.values);
    _rebuild();
    touch();
    await sealWaitingNow();
    unawaited(_openAiIndex(key));
  }

  Future<void> _openAiIndex(List<int> key) async {
    try {
      await AiIndex.instance.openVault(key);
      AiIndexer.instance.schedule();
    } catch (e) {
      debugPrint('Could not open the vault AI index: $e');
    }
  }

  // ------------------------------------------------------------------ lock

  /// Saves and closes editors showing vault entries, forgets the key and
  /// the opened entries, and deletes every decrypted copy.
  Future<void> lock() {
    if (state.value != VaultState.unlocked) {
      return _locking ?? Future<void>.value();
    }
    return _locking ??= _lock().whenComplete(() => _locking = null);
  }

  Future<void> _lock() async {
    _idle?.cancel();
    _idle = null;
    _sealSoon?.cancel();
    for (final editor in _editors.toList()) {
      // * One whose entry sync dropped while open still shows vault text:
      // * it closes, with nothing left to save into.
      if (!VaultEntries.wasShown(editor.id)) continue;
      if (VaultEntries.contains(editor.id)) {
        try {
          editor.flush();
        } catch (e) {
          debugPrint('Could not save a vault editor: $e');
        }
      }
      editor.close();
    }
    if (VaultEntries.contains(selectedEntryId.value)) {
      selectedEntryId.value = '';
    }
    await VaultEntries.settle();
    VaultMediaQueue.cancel();
    VaultEntries.close();
    AiIndex.instance.dropVault();
    _key = null;
    state.value = VaultState.locked;
    _rebuild();
    // * Decoded vault photos stay in memory otherwise.
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    await DecryptedMedia.wipe(keep: await _plainMediaInUse());
  }

  Future<Set<String>> _plainMediaInUse() async {
    try {
      final path = journalBox.path;
      if (!journalBox.isOpen || path == null) return {};
      return await mediaInUseOnPhone(File(path).parent);
    } catch (e) {
      debugPrint('Could not list media in use: $e');
      return {};
    }
  }

  /// Runs [action] (a picker, the camera, a share sheet, a permission
  /// dialog) without locking when the app goes to the background for it.
  /// If the writer stays away longer than the lock time, the vault locks
  /// when they come back.
  ///
  /// The same count as [ExternalActivity], so pickers the app already runs
  /// through it are covered too.
  Future<T> away<T>(Future<T> Function() action) =>
      ExternalActivity.run(action);

  /// A touch: restarts the idle timer.
  void touch() {
    if (state.value != VaultState.unlocked) return;
    _idle?.cancel();
    _idle = startTimer(_lockAfter, () {
      _idle = null;
      lock();
    });
  }

  Duration get _lockAfter {
    final minutes = appData.value.vaultLockMinutes;
    return Duration(minutes: minutes < 1 ? 1 : minutes);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (this.state.value != VaultState.unlocked) {
      _leftAt = null;
      return;
    }
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        if (ExternalActivity.active) {
          _leftAt ??= clock();
        } else {
          lock();
        }
      case AppLifecycleState.resumed:
        final left = _leftAt;
        _leftAt = null;
        if (left != null && clock().difference(left) >= _lockAfter) {
          lock();
        } else {
          touch();
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  // --------------------------------------------------------------- sealing

  /// Seals every waiting entry while unlocked, except ones open in an
  /// editor or held for the tea question. A failure leaves that entry
  /// waiting. Compacts the box afterwards, so the plain records written
  /// while they waited leave the file.
  Future<void> sealWaitingNow() async {
    if (state.value != VaultState.unlocked || !journalBox.isOpen) return;
    final editing = openEditors;
    final waiting = [
      for (final e in journalBox.values)
        if (e.waitingForVault &&
            !e.isDeleted &&
            e.id != null &&
            !editing.contains(e.id) &&
            !_held.contains(e.id))
          e,
    ];
    if (waiting.isEmpty) return;
    var sealed = 0;
    for (final entry in waiting) {
      if (state.value != VaultState.unlocked) break;
      try {
        await VaultEntries.sealWaiting(entry);
        sealed++;
      } catch (e) {
        debugPrint('Could not seal ${entry.id} into the vault: $e');
      }
    }
    if (sealed == 0) return;
    try {
      await journalBox.compact();
    } catch (e) {
      debugPrint('Could not compact the journal: $e');
    }
    _rebuild();
    _scheduleSync();
  }

  /// A waiting entry was saved: seal it in a moment if nothing holds it.
  void waitingEntrySaved() {
    if (state.value != VaultState.unlocked) return;
    _sealSoon?.cancel();
    _sealSoon = startTimer(const Duration(seconds: 2), () {
      _sealSoon = null;
      sealWaitingNow();
    });
  }

  // ------------------------------------------------------------ sync/merge

  /// Sync merged in [incoming]. The same vault: take its newer PIN and
  /// recovery wraps. An earlier vault from another phone: ours retires and
  /// the vault locks; once unlocked with the winning PIN, [moveRetired]
  /// re-seals our stubs with the winning key.
  Future<void> adoptRecord(VaultKeyRecord incoming) async {
    final local = _record;
    if (local == null) {
      await _saveRecord(incoming);
      state.value = VaultState.locked;
      return;
    }
    if (local.vaultId == incoming.vaultId) {
      if (incoming.updatedAt.isAfter(local.updatedAt)) {
        await _saveRecord(incoming);
      }
      return;
    }
    if (!identical(pickVaultKey(local, incoming), incoming)) return;
    final retired = [...?(_box?.get(_retiredKey) as List?), local.toJson()];
    await _box?.put(_retiredKey, retired);
    await lock();
    // * The fingerprint copy holds the retired key.
    final uid = _uid;
    if (uid != null) await _dropFingerprint(uid);
    await _saveRecord(incoming);
    state.value = VaultState.locked;
  }

  /// Moves the stubs of retired vaults that [pin] opens into this vault.
  /// False when [pin] opens none of them.
  Future<bool> moveRetired(String pin) async {
    final box = _box;
    if (box == null || state.value != VaultState.unlocked) return false;
    final retired = [
      for (final raw in (box.get(_retiredKey) as List?) ?? const [])
        if (VaultKeyRecord.fromJson(raw) case final r?) r,
    ];
    var opened = false;
    final left = <Map<String, dynamic>>[];
    for (final record in retired) {
      final key = await vc.unwrapWithPin(
        pin,
        record.pinSalt,
        record.pinIterations,
        record.pinWrapped,
      );
      if (key == null) {
        left.add(record.toJson());
        continue;
      }
      opened = true;
      final old = await JournalCipher.fromJournalKey(key);
      var allMoved = true;
      for (final stub in journalBox.values.toList()) {
        if (!stub.isVaultStub || stub.isDeleted) continue;
        if (vaultIdOf(stub.sealed!) != record.vaultId) continue;
        try {
          await VaultEntries.adoptStub(old, stub);
        } catch (e) {
          allMoved = false;
          debugPrint('Could not move ${stub.id} into the vault: $e');
        }
      }
      if (!allMoved) left.add(record.toJson());
    }
    await box.put(_retiredKey, left);
    if (opened) {
      await journalBox.compact();
      _rebuild();
      _scheduleSync();
    }
    return opened;
  }

  // ---------------------------------------------------------------- helpers

  Future<void> _saveRecord(VaultKeyRecord record) async {
    _record = record;
    await _box?.put(_recordKey, record.toJson());
  }

  String get _throttleKey => 'vault_throttle_$_uid';

  Future<void> _readThrottle() async {
    _fails = 0;
    _until = null;
    try {
      final raw = await _secure.read(key: _throttleKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      final fails = decoded['fails'], until = decoded['until'];
      if (fails is int) _fails = fails;
      if (until is int) _until = DateTime.fromMillisecondsSinceEpoch(until);
    } catch (e) {
      debugPrint('Could not read the PIN wait: $e');
    }
  }

  Future<void> _failed() async {
    _fails++;
    final wait = pinWait(_fails);
    _until = wait == Duration.zero ? null : clock().add(wait);
    await _secure.write(
      key: _throttleKey,
      value: jsonEncode({
        'fails': _fails,
        'until': _until?.millisecondsSinceEpoch,
      }),
    );
  }

  Future<void> _resetThrottle() async {
    _fails = 0;
    _until = null;
    await _secure.delete(key: _throttleKey);
  }

  void _rebuild() {
    if (Get.isRegistered<JournalEntriesController>()) {
      JournalEntriesController.instance.updateJournalEntriesList();
    }
  }

  void _scheduleSync() {
    if (Get.isRegistered<SyncService>()) SyncService.instance.scheduleSoon();
  }

  @visibleForTesting
  List<int>? get keyForTest => _key;
}
