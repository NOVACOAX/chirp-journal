import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/let_go_log.dart';
import 'package:chirp_journal/services/streak_moments.dart';
import 'package:chirp_journal/services/streak_service.dart';
import 'package:chirp_journal/services/streaks.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';

/// Counts sync requests instead of syncing.
class _Sync extends SyncService {
  int scheduled = 0;

  @override
  // ignore: must_call_super
  void onInit() {}

  @override
  // ignore: must_call_super
  void onClose() {}

  @override
  void scheduleSoon() => scheduled++;
}

/// An entry dated [at] and made then (old enough that the backfill limit
/// doesn't apply).
JournalModel _entry(DateTime at) =>
    JournalModel(id: '${at.microsecondsSinceEpoch}', timestamp: at);

void main() {
  late Directory temp;
  late _Sync sync;
  final service = StreakService.instance;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('streak_service_test');
    Hive.init(temp.path);
    sync = Get.put<SyncService>(_Sync()) as _Sync;
    await service.open('user1');
  });

  tearDown(() async {
    await service.close();
    await LetGoLog.instance.close();
    service.clock = DateTime.now;
    allJournalEntries.clear();
    Get.reset();
    await Hive.close();
    temp.deleteSync(recursive: true);
  });

  group('BadgeSyncStore', () {
    test("reads and writes the open account's badges", () async {
      await service.mergeEarned({'entries-1': 5}, scheduleSync: false);
      final store = BadgeSyncStore('user1');
      expect(store.read(), {'entries-1': 5});
      await store.write({'moods-1': 7});
      expect(service.earned, {'entries-1': 5, 'moods-1': 7});
    });

    test(
      'made for another account, it reads nothing and writes nothing',
      () async {
        final store = BadgeSyncStore('user1');
        // * Signed out and in as someone else during a long run.
        await service.open('user2');
        await service.mergeEarned({'entries-1': 5}, scheduleSync: false);
        expect(store.read(), isEmpty);
        await store.write({'moods-1': 7});
        expect(service.earned, {'entries-1': 5});
      },
    );
  });

  test('the box is streak_<uid>', () {
    expect(StreakService.boxName('user1'), 'streak_user1');
    expect(service.uid, 'user1');
  });

  group('earned badges', () {
    test('mergeEarned keeps the earliest time and says what changed', () async {
      expect(await service.mergeEarned({'entries-1': 200}), isTrue);
      expect(await service.mergeEarned({'entries-1': 100}), isTrue);
      expect(service.earned, {'entries-1': 100});

      expect(await service.mergeEarned({'entries-1': 300}), isFalse);
      expect(await service.mergeEarned({}), isFalse);
      expect(service.earned, {'entries-1': 100});

      expect(await service.mergeEarned({'moods-1': 50}), isTrue);
      expect(service.earned, {'entries-1': 100, 'moods-1': 50});
    });

    test('mergeEarned asks for a sync only when something changed', () async {
      await service.mergeEarned({'entries-1': 100});
      expect(sync.scheduled, 1);
      await service.mergeEarned({'entries-1': 100});
      expect(sync.scheduled, 1);
    });

    test('a merge from sync does not ask for another sync', () async {
      expect(
        await service.mergeEarned({'entries-1': 100}, scheduleSync: false),
        isTrue,
      );
      expect(service.earned, {'entries-1': 100});
      expect(sync.scheduled, 0);
    });

    test('mergeEarned changes nothing when no account is open', () async {
      await service.close();
      expect(await service.mergeEarned({'entries-1': 100}), isFalse);
      expect(service.earned, isEmpty);
      expect(sync.scheduled, 0);
    });

    test('addEarned stores new ids at the time and keeps older ones', () async {
      final first = DateTime.utc(2026, 12, 1);
      final later = DateTime.utc(2026, 12, 9);
      await service.addEarned({'entries-1'}, first);
      await service.addEarned({'entries-1', 'entries-2'}, later);

      expect(service.earned, {
        'entries-1': first.millisecondsSinceEpoch,
        'entries-2': later.millisecondsSinceEpoch,
      });
      expect(sync.scheduled, 2);
    });

    test('earned badges survive closing and opening again', () async {
      await service.mergeEarned({'entries-1': 100});
      await service.close();
      expect(service.earned, isEmpty);
      expect(service.uid, isNull);

      await service.open('user1');
      expect(service.earned, {'entries-1': 100});

      final box = await Hive.openBox<dynamic>('streak_user1');
      expect(box.get('earned'), {'entries-1': 100});
    });

    test('each account has its own badges', () async {
      await service.mergeEarned({'entries-1': 100});
      await service.open('user2');
      expect(service.earned, isEmpty);
      await service.mergeEarned({'moods-1': 5});

      await service.open('user1');
      expect(service.earned, {'entries-1': 100});
    });
  });

  group('moment memory', () {
    test('starts empty', () {
      expect(service.memory.toJson(), MomentMemory().toJson());
    });

    test('saveMemory survives closing and opening again', () async {
      final memory = MomentMemory(
        shownMilestones: {'2026-12-05:3'},
        lastRiskDay: '2026-12-09',
        baselined: true,
      );
      await service.saveMemory(memory);
      await service.close();
      expect(service.memory.toJson(), MomentMemory().toJson());

      await service.open('user1');
      expect(service.memory.toJson(), memory.toJson());
    });

    test('changing the returned memory changes nothing stored', () async {
      service.memory.baselined = true;
      expect(service.memory.baselined, isFalse);
    });
  });

  test('clear empties badges and memory, here and on disk', () async {
    await service.mergeEarned({'entries-1': 100});
    await service.saveMemory(MomentMemory(baselined: true));
    await service.clear();
    expect(service.earned, isEmpty);
    expect(service.memory.baselined, isFalse);

    final box = await Hive.openBox<dynamic>('streak_user1');
    expect(box.get('earned'), isNull);
    expect(box.get('memory'), isNull);

    await service.close();
    await service.open('user1');
    expect(service.earned, isEmpty);
    expect(service.memory.baselined, isFalse);
  });

  group('recompute', () {
    final now = DateTime(2026, 12, 9, 10);

    setUp(() => service.clock = () => now);

    test('works out the streak from allJournalEntries', () {
      allJournalEntries.assignAll([
        _entry(DateTime(2026, 12, 6, 9)),
        _entry(DateTime(2026, 12, 7, 9)),
        _entry(DateTime(2026, 12, 8, 9)),
      ]);
      service.recompute();
      expect(service.state.value.current, 3);
      expect(service.state.value.writtenToday, isFalse);
      expect(service.state.value.atRisk, isTrue);

      allJournalEntries.add(_entry(DateTime(2026, 12, 9, 8)));
      service.recompute();
      expect(service.state.value.current, 4);
      expect(service.state.value.writtenToday, isTrue);
    });

    test('a deleted entry does not count', () {
      final entry = _entry(DateTime(2026, 12, 9, 8));
      allJournalEntries.assignAll([entry..deletedAt = DateTime(2026, 12, 9)]);
      service.recompute();
      expect(service.state.value.current, 0);
    });

    test('a rant let go counts for its day', () async {
      await LetGoLog.instance.open('user1');
      await LetGoLog.instance.merge([
        DateTime(2026, 12, 8, 22).millisecondsSinceEpoch,
      ]);
      allJournalEntries.assignAll([_entry(DateTime(2026, 12, 9, 8))]);
      service.recompute();
      expect(service.state.value.current, 2);
    });

    test('uses the clock for today', () {
      allJournalEntries.assignAll([
        _entry(DateTime(2026, 12, 6, 9)),
        _entry(DateTime(2026, 12, 7, 9)),
      ]);
      service.clock = () => DateTime(2026, 12, 20);
      service.recompute();
      expect(service.state.value.current, 0);
      expect(service.state.value.longest, 2);
    });

    test('with no account open the streak is empty', () async {
      allJournalEntries.assignAll([_entry(DateTime(2026, 12, 9, 8))]);
      await service.close();
      service.recompute();
      expect(service.state.value, same(StreakState.empty));
    });

    test('close forgets the state', () async {
      allJournalEntries.assignAll([_entry(DateTime(2026, 12, 9, 8))]);
      service.recompute();
      await service.close();
      expect(service.state.value.current, 0);
      expect(service.state.value, same(StreakState.empty));
    });
  });
}
