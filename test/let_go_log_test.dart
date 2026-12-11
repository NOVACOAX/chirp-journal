import 'dart:io';

import 'package:chirp_journal/services/let_go_log.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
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

void main() {
  late Directory temp;
  late _Sync sync;
  final log = LetGoLog.instance;

  setUp(() async {
    temp = await Directory.systemTemp.createTemp('let_go_log_test');
    Hive.init(temp.path);
    sync = Get.put<SyncService>(_Sync()) as _Sync;
    await log.open('user1');
  });

  tearDown(() async {
    await log.close();
    Get.reset();
    await Hive.close();
    temp.deleteSync(recursive: true);
  });

  test('record keeps only the time, in UTC milliseconds', () async {
    final at = DateTime.utc(2026, 12, 9, 10, 30);
    await log.record(at);
    expect(log.times, {at.millisecondsSinceEpoch});

    final box = await Hive.openBox<dynamic>('letgo_user1');
    expect(box.keys, ['times']);
    expect(box.get('times'), [at.millisecondsSinceEpoch]);
  });

  test('record without a time uses now', () async {
    final before = DateTime.now().millisecondsSinceEpoch;
    await log.record();
    final after = DateTime.now().millisecondsSinceEpoch;
    expect(log.times.single, inInclusiveRange(before, after));
  });

  test('record asks for a sync soon', () async {
    await log.record(DateTime.utc(2026, 12, 9));
    expect(sync.scheduled, 1);
  });

  test(
    'recordedHere holds only times let go on this phone, until close',
    () async {
      final here = DateTime.utc(2026, 12, 9, 10);
      final there = DateTime.utc(2026, 12, 8, 10);
      await log.record(here);
      await log.merge({there.millisecondsSinceEpoch});
      expect(log.recordedHere, {here.millisecondsSinceEpoch});
      await log.close();
      await log.open('user1');
      expect(log.recordedHere, isEmpty);
      expect(log.times, hasLength(2));
    },
  );

  group('LetGoSyncStore', () {
    test("reads and writes the open account's log", () async {
      await log.record(DateTime.utc(2026, 12, 9));
      final store = LetGoSyncStore('user1');
      expect(store.read(), log.times);
      await store.write({1, ...log.times});
      expect(log.times, contains(1));
    });

    test(
      'made for another account, it reads nothing and writes nothing',
      () async {
        final store = LetGoSyncStore('user1');
        await log.open('user2');
        await log.record(DateTime.utc(2026, 12, 9));
        expect(store.read(), isEmpty);
        await store.write({1});
        expect(log.times, {DateTime.utc(2026, 12, 9).millisecondsSinceEpoch});
      },
    );
  });

  test('the log survives closing and opening again', () async {
    await log.record(DateTime.utc(2026, 12, 9));
    await log.close();
    expect(log.times, isEmpty);

    await log.open('user1');
    expect(log.times, {DateTime.utc(2026, 12, 9).millisecondsSinceEpoch});
  });

  test('each account has its own log', () async {
    await log.record(DateTime.utc(2026, 12, 9));
    await log.open('user2');
    expect(log.times, isEmpty);
    await log.record(DateTime.utc(2026, 12, 10));

    await log.open('user1');
    expect(log.times, {DateTime.utc(2026, 12, 9).millisecondsSinceEpoch});
  });

  test('countBetween counts the start but not the end', () async {
    final start = DateTime.utc(2026, 12, 1);
    final end = DateTime.utc(2026, 12, 8);
    await log.record(start);
    await log.record(start.add(const Duration(days: 3)));
    await log.record(end);
    await log.record(start.subtract(const Duration(milliseconds: 1)));

    expect(log.countBetween(start, end), 2);
    // * Local times mean the same instants.
    expect(log.countBetween(start.toLocal(), end.toLocal()), 2);
  });

  test('merge adds what is new and says whether anything was', () async {
    await log.record(DateTime.fromMillisecondsSinceEpoch(1, isUtc: true));
    expect(await log.merge([1, 2, 3]), isTrue);
    expect(log.times, {1, 2, 3});
    expect(await log.merge([2, 3]), isFalse);

    await log.close();
    await log.open('user1');
    expect(log.times, {1, 2, 3});
  });

  test('merge does not ask for a sync', () async {
    await log.merge([1]);
    expect(sync.scheduled, 0);
  });

  test('clear empties the log on disk', () async {
    await log.record(DateTime.utc(2026, 12, 9));
    await log.clear();
    expect(log.times, isEmpty);

    await log.close();
    await log.open('user1');
    expect(log.times, isEmpty);
  });
}
