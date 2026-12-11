import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';

/// When the account's rants were let go, and nothing else: no text, no
/// length, no media. One Hive box per account, `letgo_<uid>`, holding the
/// times (UTC milliseconds) under `'times'`. Syncs as one record merged as a
/// set union across devices, so a time is never lost.
class LetGoLog {
  LetGoLog._();

  static final _instance = LetGoLog._();
  static LetGoLog get instance => _instance;

  static const _key = 'times';
  static String boxName(String uid) => 'letgo_$uid';

  /// Every let-go time of the open account, in UTC milliseconds.
  final RxSet<int> times = <int>{}.obs;

  Box<dynamic>? _box;
  String? _uid;

  final Set<int> _recordedHere = {};

  /// The times let go on this phone since the log opened, in memory only.
  Set<int> get recordedHere => Set.unmodifiable(_recordedHere);

  /// The account whose log is open, if any.
  String? get uid => _uid;

  /// Opens account [uid]'s log, closing any other.
  Future<void> open(String uid) async {
    if (_uid == uid && (_box?.isOpen ?? false)) return;
    await close();
    final box = await Hive.openBox<dynamic>(boxName(uid));
    _box = box;
    _uid = uid;
    final stored = box.get(_key);
    times.assignAll(stored is List ? stored.whereType<int>() : const <int>[]);
  }

  Future<void> close() async {
    final box = _box;
    _box = null;
    _uid = null;
    times.clear();
    _recordedHere.clear();
    await box?.close();
  }

  /// Notes that a rant was let go at [at] (now by default), and syncs soon.
  Future<void> record([DateTime? at]) async {
    final time = (at ?? DateTime.now()).millisecondsSinceEpoch;
    times.add(time);
    _recordedHere.add(time);
    await _save();
    if (Get.isRegistered<SyncService>()) SyncService.instance.scheduleSoon();
  }

  /// Adds [other] to the log. Returns whether any time was new.
  Future<bool> merge(Iterable<int> other) async {
    final before = times.length;
    times.addAll(other);
    if (times.length == before) return false;
    await _save();
    return true;
  }

  /// Let-gos from [start] (included) to [end] (not included).
  int countBetween(DateTime start, DateTime end) {
    final from = start.millisecondsSinceEpoch;
    final to = end.millisecondsSinceEpoch;
    return times.where((t) => t >= from && t < to).length;
  }

  /// Removes every time, here and on disk.
  Future<void> clear() async {
    times.clear();
    await _box?.clear();
  }

  Future<void> _save() async {
    final box = _box;
    if (box == null || !box.isOpen) return;
    await box.put(_key, times.toList()..sort());
  }
}
