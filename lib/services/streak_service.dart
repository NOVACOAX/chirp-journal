import 'package:chirp_journal/services/badges.dart' as badges;
import 'package:chirp_journal/services/let_go_log.dart';
import 'package:chirp_journal/services/streak_moments.dart';
import 'package:chirp_journal/services/streaks.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';

/// The open account's streak, earned badges and what this phone has shown.
/// One Hive box per account, `streak_<uid>`: badge id to earned time (UTC
/// milliseconds) under `'earned'`, and [MomentMemory] as JSON under
/// `'memory'`. Badges sync; the memory stays on this phone. The streak
/// itself is never stored, only worked out from the journal.
class StreakService {
  StreakService._();

  static final _instance = StreakService._();
  static StreakService get instance => _instance;

  static const _earnedKey = 'earned';
  static const _memoryKey = 'memory';
  static String boxName(String uid) => 'streak_$uid';

  /// Where "now" comes from. Tests set it.
  DateTime Function() clock = DateTime.now;

  /// The streak as of the last [recompute].
  final Rx<StreakState> state = StreakState.empty.obs;

  /// Badge id to the earliest time it was earned, in UTC milliseconds.
  final RxMap<String, int> earned = <String, int>{}.obs;

  MomentMemory _memory = MomentMemory();
  Box<dynamic>? _box;
  String? _uid;

  /// The account whose box is open, if any.
  String? get uid => _uid;

  /// What this phone has shown. A copy: pass changes to [saveMemory].
  MomentMemory get memory => _memory.copy();

  /// Opens account [uid]'s box, closing any other.
  Future<void> open(String uid) async {
    if (_uid == uid && (_box?.isOpen ?? false)) return;
    await close();
    final box = await Hive.openBox<dynamic>(boxName(uid));
    _box = box;
    _uid = uid;

    final stored = box.get(_earnedKey);
    earned.assignAll({
      if (stored is Map)
        for (final e in stored.entries)
          if (e.key is String && e.value is int)
            e.key as String: e.value as int,
    });

    final memory = box.get(_memoryKey);
    _memory = memory is Map
        ? MomentMemory.fromJson(Map<String, dynamic>.from(memory))
        : MomentMemory();
  }

  Future<void> close() async {
    final box = _box;
    _box = null;
    _uid = null;
    earned.clear();
    _memory = MomentMemory();
    state.value = StreakState.empty;
    await box?.close();
  }

  /// Works the streak out again from every live entry and let-go. Empty
  /// when no account is open, so it is never the last account's streak.
  void recompute() {
    if (_uid == null) {
      state.value = StreakState.empty;
      return;
    }
    final now = clock();
    state.value = computeStreak(
      writtenDays(allJournalEntries, LetGoLog.instance.times, now),
      now,
    );
  }

  /// Adds [other] to the earned badges, keeping the earliest time for each,
  /// and syncs soon unless [scheduleSync] is false (badges that came from
  /// sync). Returns whether anything changed; nothing does when no account
  /// is open.
  Future<bool> mergeEarned(
    Map<String, int> other, {
    bool scheduleSync = true,
  }) async {
    if (!(_box?.isOpen ?? false)) return false;
    final merged = badges.mergeEarned(earned, other);
    final changed =
        merged.length != earned.length ||
        merged.entries.any((e) => earned[e.key] != e.value);
    if (!changed) return false;
    earned.assignAll(merged);
    await _put(_earnedKey, Map<String, int>.of(earned));
    if (scheduleSync && Get.isRegistered<SyncService>()) {
      SyncService.instance.scheduleSoon();
    }
    return true;
  }

  /// Marks badges [ids] earned at [at]; ones earned before keep their time.
  Future<void> addEarned(Set<String> ids, DateTime at) =>
      mergeEarned({for (final id in ids) id: at.millisecondsSinceEpoch});

  Future<void> saveMemory(MomentMemory memory) async {
    _memory = memory.copy();
    await _put(_memoryKey, _memory.toJson());
  }

  /// Forgets earned badges and the memory, here and on disk.
  Future<void> clear() async {
    earned.clear();
    _memory = MomentMemory();
    final box = _box;
    if (box == null || !box.isOpen) return;
    await box.deleteAll([_earnedKey, _memoryKey]);
  }

  Future<void> _put(String key, Object value) async {
    final box = _box;
    if (box == null || !box.isOpen) return;
    await box.put(key, value);
  }
}
