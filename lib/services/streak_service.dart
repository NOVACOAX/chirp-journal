import 'dart:async';

import 'package:chirp_journal/screens/streaks/streak_moment_screen.dart';
import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/services/badges.dart' as badges;
import 'package:chirp_journal/services/home_widget_sync.dart';
import 'package:chirp_journal/services/let_go_log.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/streak_moments.dart';
import 'package:chirp_journal/services/streaks.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';

/// The open account's streak, earned badges and what this phone has shown.
/// One Hive box per account, `streak_<uid>`: badge id to earned time (UTC
/// milliseconds) under `'earned'`, and [MomentMemory] as JSON under
/// `'memory'`. Badges sync; the memory stays on this phone. The streak
/// itself is never stored, only worked out from the journal.
///
/// It also decides when the full-screen moments show ([check]): when the
/// journal opens and when the app comes back (after the first sync), when
/// the last editor closes, and after an import. Never while an editor, a
/// sheet or a dialog is open: such a check waits and runs later.
class StreakService with WidgetsBindingObserver {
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

  /// How long after the last editor closes the check runs, so the entry's
  /// save and any closing sheet are done.
  static const _editorGrace = Duration(milliseconds: 500);

  /// How often a check held back by a sheet or dialog tries again.
  static const _retryEvery = Duration(seconds: 1);

  bool _observing = false;

  /// A check after sync is already waiting for the run to end.
  bool _afterSyncQueued = false;

  /// Goes up on [close], so a check from before doesn't touch the next one.
  int _session = 0;
  int _editors = 0;
  bool _checking = false;
  bool _pending = false;
  bool _pendingCelebrate = false;
  Timer? _afterEditor;
  Timer? _retry;

  /// Celebrations left unshown because a moment's button opened an editor.
  /// They come first at the next check.
  List<StreakMoment> _later = const [];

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
    _afterEditor?.cancel();
    _retry?.cancel();
    // * A check still waiting on a screen belongs to the last account.
    _session++;
    _checking = false;
    _pending = false;
    _pendingCelebrate = false;
    _later = const [];
    _afterSyncQueued = false;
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
    final written = writtenDays(
      allJournalEntries,
      LetGoLog.instance.times,
      now,
    );
    state.value = computeStreak(written, now);
    unawaited(
      HomeWidgetSync.updateStreak(
        forecast: streakForecast(written, now),
        writtenToday: state.value.writtenToday,
        now: now,
      ),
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

  /// The journal is open (the wrapper's first frame): checks once this
  /// session's first sync is done, and from now on each time the app comes
  /// back to the front.
  Future<void> checkOnOpen() async {
    if (!_observing) {
      _observing = true;
      WidgetsBinding.instance.addObserver(this);
    }
    await _checkAfterSync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // * A day may have ended while the app was away.
    recompute();
    unawaited(() async {
      // * Sync starts its own resume run from this same round of
      // * observers; once it has, [SyncService.settled] waits for it.
      await Future<void>.value();
      await _checkAfterSync();
    }());
  }

  Future<void> _checkAfterSync() async {
    final uid = _uid, session = _session;
    if (uid == null) return;
    if (Get.isRegistered<SyncService>()) {
      await SyncService.instance.settled();
    }
    // * Signing out releases the wait before this box closes: the old
    // * account's moments mustn't show over Welcome.
    if (_session != session || _uid != uid || !_signedIn(uid)) return;
    await check(celebrate: false);
  }

  /// [uid] is still the signed-in account (always, without an
  /// [AccountService], as in tests).
  bool _signedIn(String uid) =>
      !Get.isRegistered<AccountService>() || AccountService.instance.uid == uid;

  /// Entries, let-gos or badges came in by sync. What they reach without
  /// this phone's own writing (entries made and rants let go here since
  /// sign-in) is marked shown and earned now, without a screen, even while
  /// an editor is open: the next check after an editor closes then
  /// celebrates only what this phone's writing reached. A check without
  /// celebrations follows once the run is done (held, like any check,
  /// while an editor, sheet or dialog is open).
  void syncLanded() {
    final uid = _uid;
    if (uid == null || !_signedIn(uid) || !(_box?.isOpen ?? false)) return;
    recompute();
    final now = clock();
    final ownLetGos = LetGoLog.instance.recordedHere;
    final others = [
      for (final e in allJournalEntries)
        if (e.id == null || !NewEntries.isCreated(e.id!)) e,
    ];
    final synced = computeStreak(
      writtenDays(
        others,
        LetGoLog.instance.times.where((t) => !ownLetGos.contains(t)),
        now,
      ),
      now,
    );
    final next = _memory.copy();
    markMilestonesShown(next, synced);
    // * Both change what is held in memory before their first await, so a
    // * check that starts meanwhile already sees them.
    unawaited(saveMemory(next));
    final reached = badges.reachedBadges(badges.badgeCounts(others, synced));
    final fresh = reached.difference(earned.keys.toSet());
    if (fresh.isNotEmpty) unawaited(addEarned(fresh, now));

    if (_afterSyncQueued) return;
    _afterSyncQueued = true;
    final session = _session;
    unawaited(
      _checkAfterSync().whenComplete(() {
        if (_session == session) _afterSyncQueued = false;
      }),
    );
  }

  /// Entries came in from a file: new badges and milestones are stored
  /// without a screen. The streak is up to date when this returns its
  /// future; the check itself may wait for a sheet or dialog.
  Future<void> checkAfterImport() async {
    recompute();
    await check(celebrate: false);
  }

  /// An editor (the entry editor or the rant page) is on screen.
  void editorOpened() {
    _editors++;
    _afterEditor?.cancel();
  }

  /// An editor has gone. Once none is left, writing on this phone gets its
  /// celebrations, after a moment for the save and any closing sheet.
  void editorClosed() {
    if (_editors > 0) _editors--;
    if (_editors > 0 || _uid == null) return;
    _afterEditor?.cancel();
    _afterEditor = Timer(_editorGrace, () => check(celebrate: true));
  }

  bool get _overlayOpen =>
      (Get.isDialogOpen ?? false) ||
      (Get.isBottomSheetOpen ?? false) ||
      Get.routing.route is PopupRoute;

  /// Works the streak out, stores new badges and what was shown, then
  /// shows the moments due, one after another. [celebrate] only after
  /// writing on this phone: otherwise milestones and badges are stored
  /// without a screen. Held back while an editor, sheet or dialog is open,
  /// or another check is running, and run later.
  Future<void> check({required bool celebrate}) async {
    final uid = _uid;
    if (uid == null || !_signedIn(uid)) return;
    if (_editors > 0 || _checking || _overlayOpen) {
      _pending = true;
      _pendingCelebrate |= celebrate;
      if (_editors == 0 && !_checking) _retryLater();
      return;
    }
    celebrate |= _pendingCelebrate;
    _pending = false;
    _pendingCelebrate = false;
    _retry?.cancel();
    _checking = true;
    final session = _session;
    try {
      recompute();
      final now = clock();
      final streak = state.value;
      final plan = planMoments(
        state: streak,
        memory: _memory,
        reached: badges.reachedBadges(
          badges.badgeCounts(allJournalEntries, streak),
        ),
        earned: earned.keys.toSet(),
        now: now,
        celebrate: celebrate,
      );
      if (plan.newlyEarned.isNotEmpty) {
        await addEarned(plan.newlyEarned, now);
      }
      // * Another account opened meanwhile: this plan isn't its memory.
      if (_session != session) return;
      // * Milestones a sync marked while the badges were stored stay
      // * marked.
      await saveMemory(
        plan.memory..shownMilestones.addAll(_memory.shownMilestones),
      );
      if (_session != session) return;
      await _show(_queue(plan.moments), session);
    } finally {
      if (_session == session) _checking = false;
    }
    if (_pending && _session == session) unawaited(check(celebrate: false));
  }

  void _retryLater() {
    _retry?.cancel();
    _retry = Timer(_retryEvery, () {
      if (_pending) check(celebrate: false);
    });
  }

  /// [fresh] after any celebrations left from last time, in show order,
  /// with one freeze screen (for every frozen day), one milestone (the
  /// highest) and one badges screen.
  List<StreakMoment> _queue(List<StreakMoment> fresh) {
    final all = [..._later, ...fresh];
    _later = const [];
    StreakMoment? milestone;
    final badgeIds = <String>{};
    final frozen = <StreakMoment>[];
    final rest = <StreakMoment>[];
    for (final m in all) {
      switch (m.kind) {
        case MomentKind.milestone:
          if (milestone == null || m.count > milestone.count) milestone = m;
        case MomentKind.badges:
          badgeIds.addAll(m.badgeIds);
        case MomentKind.freezeUsed:
          frozen.add(m);
        default:
          rest.add(m);
      }
    }
    if (frozen.isNotEmpty) {
      rest.add(
        StreakMoment(
          kind: MomentKind.freezeUsed,
          count: frozen.last.count,
          day: frozen.first.day,
          days: [for (final m in frozen) ...m.days],
        ),
      );
    }
    return [
      for (final kind in MomentKind.values)
        for (final m in rest)
          if (m.kind == kind) m,
      if (milestone != null) milestone,
      if (badgeIds.isNotEmpty)
        StreakMoment(
          kind: MomentKind.badges,
          badgeIds: badgeIds.toList()..sort(),
        ),
    ];
  }

  /// Shows [moments] in turn. One whose button opened an editor ends the
  /// run; celebrations after it wait for the next check.
  Future<void> _show(List<StreakMoment> moments, int session) async {
    for (var i = 0; i < moments.length; i++) {
      if (_session != session || Get.key.currentState == null) return;
      final wrote = await Get.to<bool>(
        () => StreakMomentScreen(moment: moments[i]),
        fullscreenDialog: true,
        preventDuplicates: false,
      );
      if (wrote == true) {
        _later = [
          for (final m in moments.skip(i + 1))
            if (m.kind == MomentKind.milestone || m.kind == MomentKind.badges)
              m,
        ];
        return;
      }
    }
  }
}
