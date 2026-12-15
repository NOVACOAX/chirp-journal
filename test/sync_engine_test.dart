import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/sync/sync_backend.dart';
import 'package:chirp_journal/services/sync/sync_engine.dart';
import 'package:chirp_journal/services/vault/vault_key_record.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

/// A backend kept in memory. Records go through JSON, like a real one.
class FakeBackend implements SyncBackend {
  final records = <String, String>{};
  final mediaFiles = <String, List<int>>{};
  final mediaCreated = <String, DateTime>{};
  final devices = <String, SyncDevice>{};
  final deletedDevices = <String>[];
  List<SyncRecord> legacy = [];
  bool legacyFinished = false;
  int version = 0;
  final changedAt = <String, int>{};
  final failUploads = <String>{};
  int pushCount = 0;

  /// The let-go record, as the server keeps it: a write older than the
  /// stored one is ignored.
  List<int>? letGo;
  DateTime? letGoAt;
  int? letGoChangedAt;
  final letGoPushes = <List<int>>[];

  void putLetGo(List<int> times, DateTime updatedAt) {
    if (letGoAt != null && syncMillis(updatedAt) < syncMillis(letGoAt!)) {
      return;
    }
    letGo = [...times];
    letGoAt = updatedAt;
    letGoChangedAt = ++version;
  }

  /// The badges record, kept the same way.
  Map<String, int>? badges;
  DateTime? badgesAt;
  int? badgesChangedAt;
  final badgesPushes = <Map<String, int>>[];

  void putBadges(Map<String, int> earned, DateTime updatedAt) {
    if (badgesAt != null && syncMillis(updatedAt) < syncMillis(badgesAt!)) {
      return;
    }
    badges = {...earned};
    badgesAt = updatedAt;
    badgesChangedAt = ++version;
  }

  void putRecord(SyncRecord record) {
    records[record.entry.id!] = jsonEncode(record.toJson());
    changedAt[record.entry.id!] = ++version;
  }

  /// The people record, kept like the badges record.
  Map<String, Map<String, Object?>>? people;
  DateTime? peopleAt;
  int? peopleChangedAt;
  final peoplePushes = <Map<String, Map<String, Object?>>>[];

  void putPeople(Map<String, Map<String, Object?>> p, DateTime updatedAt) {
    if (peopleAt != null && syncMillis(updatedAt) < syncMillis(peopleAt!)) {
      return;
    }
    people = {
      for (final e in p.entries) e.key: {...e.value},
    };
    peopleAt = updatedAt;
    peopleChangedAt = ++version;
  }

  @override
  Future<void> pushPeople(
    Map<String, Map<String, Object?>> p,
    DateTime updatedAt,
  ) async {
    peoplePushes.add(p);
    putPeople(p, updatedAt);
  }

  /// The vault-key record, kept like the let-go record: a write older than
  /// the stored one is ignored.
  String? vaultKey;
  DateTime? vaultKeyAt;
  int? vaultKeyChangedAt;
  int vaultKeyPushes = 0;

  /// Record ids in push order, the vault key as [vaultKeyRecordId].
  final pushOrder = <String>[];

  void putVaultKey(Map<String, dynamic> payload, DateTime updatedAt) {
    if (vaultKeyAt != null && syncMillis(updatedAt) < syncMillis(vaultKeyAt!)) {
      return;
    }
    vaultKey = jsonEncode(payload);
    vaultKeyAt = updatedAt;
    vaultKeyChangedAt = ++version;
  }

  VaultKeyRecord? get storedVaultKey =>
      vaultKey == null ? null : VaultKeyRecord.fromJson(jsonDecode(vaultKey!));

  SyncRecord? record(String id) => records[id] == null
      ? null
      : SyncRecord.fromJson(jsonDecode(records[id]!));

  @override
  Future<List<SyncRecord>> readLegacy() async => legacyFinished ? [] : legacy;

  @override
  Future<void> finishLegacy() async => legacyFinished = true;

  @override
  Future<SyncPull> pull(String? cursor) async {
    final since = cursor == null ? null : int.parse(cursor);
    return SyncPull(
      records: [
        for (final id in records.keys)
          if (since == null || changedAt[id]! > since) record(id)!,
      ],
      cursor: '$version',
      fullScan: since == null,
      letGo: letGo != null && (since == null || letGoChangedAt! > since)
          ? [...letGo!]
          : null,
      letGoUpdatedAt: letGoAt,
      badges: badges != null && (since == null || badgesChangedAt! > since)
          ? {...badges!}
          : null,
      badgesUpdatedAt: badgesAt,
      people: people != null && (since == null || peopleChangedAt! > since)
          ? {
              for (final e in people!.entries) e.key: {...e.value},
            }
          : null,
      peopleUpdatedAt: peopleAt,
      vaultKey:
          vaultKey != null && (since == null || vaultKeyChangedAt! > since)
          ? vaultKeyFromPayload(jsonDecode(vaultKey!))?.record
          : null,
      vaultKeyUpdatedAt: vaultKeyAt,
    );
  }

  @override
  Future<void> pushVaultKey(
    Map<String, dynamic> payload,
    DateTime updatedAt,
  ) async {
    vaultKeyPushes++;
    pushOrder.add(vaultKeyRecordId);
    putVaultKey(payload, updatedAt);
  }

  @override
  Future<void> pushLetGo(List<int> times, DateTime updatedAt) async {
    letGoPushes.add([...times]);
    putLetGo(times, updatedAt);
  }

  @override
  Future<void> pushBadges(Map<String, int> earned, DateTime updatedAt) async {
    badgesPushes.add({...earned});
    putBadges(earned, updatedAt);
  }

  @override
  Future<void> push(SyncRecord record) async {
    pushCount++;
    pushOrder.add(record.entry.id!);
    putRecord(record);
  }

  @override
  Future<void> deleteRecord(String id) async => records.remove(id);

  @override
  Future<bool> hasMedia(String hash) async => mediaFiles.containsKey(hash);

  @override
  Future<void> uploadMedia(
    String hash,
    File file, {
    required String fileName,
  }) async {
    if (failUploads.contains(fileName)) throw SyncFileException('offline');
    mediaFiles[hash] = await file.readAsBytes();
    mediaCreated[hash] = DateTime(2026, 1, 1);
  }

  /// Missing media counts as gone for good, like Drive's 404.
  bool missingIsPermanent = false;

  @override
  Future<void> downloadMedia(String hash, File target) async {
    final bytes = mediaFiles[hash];
    if (bytes == null) {
      throw SyncFileException('missing', permanent: missingIsPermanent);
    }
    await target.parent.create(recursive: true);
    await target.writeAsBytes(bytes);
  }

  @override
  Future<List<RemoteMedia>> listMedia() async => [
    for (final hash in mediaFiles.keys) RemoteMedia(hash, mediaCreated[hash]),
  ];

  @override
  Future<void> deleteMedia(String hash) async => mediaFiles.remove(hash);

  @override
  Future<void> putDevice(SyncDevice device) async =>
      devices[device.id] = device;

  @override
  Future<List<SyncDevice>> listDevices() async => devices.values.toList();

  @override
  Future<void> deleteDevice(String id) async {
    deletedDevices.add(id);
    devices.remove(id);
  }

  @override
  Future<void> close() async {}
}

class MemoryEntries implements SyncEntryStore {
  final map = <String, JournalModel>{};
  int mediaChanges = 0;

  @override
  JournalModel? get(String id) => map[id];

  @override
  List<JournalModel> get all => map.values.toList();

  @override
  Future<void> putAll(List<JournalModel> entries) async {
    for (final e in entries) {
      map[e.id!] = e;
    }
  }

  @override
  Future<void> deleteAll(List<String> ids) async => ids.forEach(map.remove);

  @override
  void mediaChanged() => mediaChanges++;
}

class MemoryLetGo implements SyncLetGoStore {
  var times = <int>{};

  @override
  Set<int> read() => {...times};

  @override
  Future<void> write(Set<int> times) async => this.times = {...times};
}

class MemoryBadges implements SyncBadgeStore {
  var earned = <String, int>{};

  @override
  Map<String, int> read() => {...earned};

  @override
  Future<void> write(Map<String, int> earned) async =>
      this.earned = {...earned};
}

class MemoryPeople implements SyncPeopleStore {
  var people = <String, Map<String, Object?>>{};

  @override
  Map<String, Map<String, Object?>> read() => {...people};

  @override
  Future<void> write(Map<String, Map<String, Object?>> merged) async =>
      people = {...merged};
}

class MemoryVaultKey implements SyncVaultKeyStore {
  VaultKeyRecord? record;
  final written = <VaultKeyRecord>[];

  @override
  VaultKeyRecord? read() => record;

  @override
  Future<void> write(VaultKeyRecord record) async {
    written.add(record);
    this.record = record;
  }
}

class DirMedia implements SyncMediaStore {
  DirMedia(this.root);
  final Directory root;

  @override
  File file(String name, SyncMediaKind kind) =>
      File('${root.path}/${kind.name}/$name');
}

class MemoryState implements SyncStateStore {
  final map = <String, Object?>{};

  @override
  Object? read(String key) => map[key];

  @override
  Future<void> write(String key, Object? value) async =>
      value == null ? map.remove(key) : map[key] = value;

  @override
  Iterable<String> get keys => map.keys.toList();
}

/// One phone: its journal, media folder and sync bookkeeping.
class Phone {
  Phone(this.name, Directory root)
    : media = DirMedia(Directory('${root.path}/$name'));

  final String name;
  final entries = MemoryEntries();
  final DirMedia media;
  final store = MemoryState();
  final letGo = MemoryLetGo();
  final badges = MemoryBadges();
  final people = MemoryPeople();
  final vaultKey = MemoryVaultKey();
  DateTime now = DateTime(2026, 6, 1, 12);
  List<String> retiredIds = const [];

  SyncEngine engine(SyncBackend backend, {String prefix = 'drive/'}) =>
      SyncEngine(
        backend: backend,
        entries: entries,
        media: media,
        state: PrefixedSyncStateStore(store, prefix),
        hashes: PrefixedSyncStateStore(store, 'hash/'),
        deviceId: name,
        deviceName: name,
        retiredDeviceIds: retiredIds,
        letGo: letGo,
        badges: badges,
        people: people,
        vaultKey: vaultKey,
        clock: () => now,
      );

  Future<SyncReport> sync(SyncBackend backend, {String prefix = 'drive/'}) =>
      engine(backend, prefix: prefix).run();

  Future<void> write(JournalModel entry) async =>
      entries.map[entry.id!] = entry;

  Future<File> addMedia(String name, String content) async {
    final file = media.file(name, SyncMediaKind.image);
    await file.parent.create(recursive: true);
    await file.writeAsString(content);
    return file;
  }
}

JournalModel entry(
  String id,
  DateTime updatedAt, {
  String text = 'hello',
  List<String> images = const [],
}) => JournalModel(
  id: id,
  json: text,
  images: [...images],
  timestamp: DateTime(2026, 1, 1),
  updatedAt: updatedAt,
);

String hashOf(String content) => md5.convert(utf8.encode(content)).toString();

void main() {
  late Directory root;
  late FakeBackend drive;
  late Phone a, b;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sync_engine_test');
    drive = FakeBackend();
    a = Phone('a', root);
    b = Phone('b', root);
  });

  tearDown(() => root.deleteSync(recursive: true));

  test('an entry written on one phone reaches the other', () async {
    await a.write(entry('e1', DateTime(2026, 5, 1), text: 'beach day'));

    await a.sync(drive);
    await b.sync(drive);

    expect(b.entries.get('e1')!.json, 'beach day');
  });

  test('a phone removes the id it went by before, once', () async {
    drive.devices['old-a'] = SyncDevice(
      id: 'old-a',
      name: 'a',
      lastSyncAt: DateTime(2026, 5, 1),
    );
    a.retiredIds = ['old-a'];

    await a.sync(drive);
    await a.sync(drive);

    expect(drive.devices.keys, ['a']);
    expect(drive.deletedDevices, ['old-a']);
  });

  test('the newer edit wins on both phones', () async {
    await a.write(entry('e1', DateTime(2026, 5, 1), text: 'old'));
    await a.sync(drive);
    await b.sync(drive);

    // * Both edit offline; b's edit is later.
    await a.write(entry('e1', DateTime(2026, 5, 2), text: 'from a'));
    await b.write(entry('e1', DateTime(2026, 5, 3), text: 'from b'));
    await a.sync(drive);
    await b.sync(drive);
    await a.sync(drive);

    expect(a.entries.get('e1')!.json, 'from b');
    expect(b.entries.get('e1')!.json, 'from b');
    expect(drive.record('e1')!.entry.json, 'from b');
  });

  test('an older remote copy never overwrites a newer local edit', () async {
    drive.putRecord(SyncRecord(entry('e1', DateTime(2026, 5, 1), text: 'old')));
    await a.write(entry('e1', DateTime(2026, 5, 9), text: 'new'));

    await a.sync(drive);

    expect(a.entries.get('e1')!.json, 'new');
    expect(drive.record('e1')!.entry.json, 'new');
  });

  test('a deletion syncs as a tombstone and is not undone', () async {
    await a.write(entry('e1', DateTime(2026, 5, 1)));
    await a.sync(drive);
    await b.sync(drive);

    final tomb = a.entries.get('e1')!..markDeleted(DateTime(2026, 5, 2));
    await a.write(tomb);
    await a.sync(drive);
    await b.sync(drive);

    expect(b.entries.get('e1')!.isDeleted, isTrue);
    expect(drive.record('e1')!.entry.isDeleted, isTrue);
  });

  test('unchanged entries are not pushed again', () async {
    await a.write(entry('e1', DateTime(2026, 5, 1)));
    await a.sync(drive);
    final pushes = drive.pushCount;

    await a.sync(drive);
    await b.sync(drive);
    await b.sync(drive);

    expect(drive.pushCount, pushes);
  });

  test('resent entries are pushed once more, unchanged', () async {
    await a.write(entry('e1', DateTime(2026, 5, 1)));
    await a.write(entry('e2', DateTime(2026, 5, 1)));
    await a.sync(drive);
    final pushes = drive.pushCount;

    // * Even right after the push, while its echo is still to be pulled.
    await a.engine(drive).run(resend: ['e2']);
    expect(drive.pushCount, pushes + 1);

    await a.sync(drive);
    expect(drive.pushCount, pushes + 1);
  });

  test('a lost remote copy is pushed again after a full scan', () async {
    await a.write(entry('e1', DateTime(2026, 5, 1)));
    await a.sync(drive);

    drive.records.clear();
    a.store.map.remove('drive/cursor');
    await a.sync(drive);

    expect(drive.record('e1'), isNotNull);
  });

  group('let-go log', () {
    test('local and remote times are merged both ways', () async {
      a.letGo.times = {1, 2};
      drive.putLetGo([2, 3], DateTime(2026, 5, 1));

      await a.sync(drive);

      expect(a.letGo.times, {1, 2, 3});
      expect(drive.letGoPushes.single..sort(), [1, 2, 3]);
    });

    test('a run with nothing new pushes nothing', () async {
      a.letGo.times = {1, 2};
      drive.putLetGo([2, 3], DateTime(2026, 5, 1));
      await a.sync(drive);

      await a.sync(drive);
      await a.sync(drive);

      expect(drive.letGoPushes, hasLength(1));
    });

    test('a phone that never let go pushes nothing', () async {
      await a.sync(drive);
      expect(drive.letGoPushes, isEmpty);
      expect(drive.letGo, isNull);
    });

    test('a phone with nothing new does not echo the remote', () async {
      drive.putLetGo([1, 2], DateTime(2026, 5, 1));
      await b.sync(drive);

      expect(b.letGo.times, {1, 2});
      expect(drive.letGoPushes, isEmpty);
    });

    test('a lost remote copy is pushed again once after a full scan', () async {
      a.letGo.times = {1, 2};
      await a.sync(drive);
      expect(drive.letGoPushes, hasLength(1));

      drive.letGo = null;
      drive.letGoAt = null;
      a.store.map.remove('drive/cursor');
      await a.sync(drive);
      await a.sync(drive);

      expect(drive.letGoPushes, hasLength(2));
      expect(drive.letGo!..sort(), [1, 2]);
    });

    test('a new let-go is pushed on the next run', () async {
      a.letGo.times = {1};
      await a.sync(drive);
      a.letGo.times.add(2);
      await a.sync(drive);

      expect(drive.letGo!..sort(), [1, 2]);
      expect(drive.letGoPushes, hasLength(2));
    });

    test('times reach every phone, whichever pushes last', () async {
      a.letGo.times = {1};
      b.letGo.times = {2};
      await a.sync(drive);
      await b.sync(drive);
      await a.sync(drive);

      expect(a.letGo.times, {1, 2});
      expect(b.letGo.times, {1, 2});
      expect(drive.letGo!..sort(), [1, 2]);
    });

    test('a phone with a slow clock still gets its times stored', () async {
      a.letGo.times = {1};
      a.now = DateTime(2026, 6, 1, 12);
      await a.sync(drive);

      // * b's clock is a day behind and it has a time a doesn't.
      b.letGo.times = {2};
      b.now = DateTime(2026, 5, 31, 12);
      await b.sync(drive);

      expect(drive.letGo!..sort(), [1, 2]);
    });

    test('a remote copy missing local times is pushed again', () async {
      a.letGo.times = {1, 2};
      await a.sync(drive);
      // * Another phone overwrote it with an older set (Drive keeps the
      // * last write).
      drive.letGo = [1];
      drive.letGoChangedAt = ++drive.version;
      await a.sync(drive);

      expect(drive.letGo!..sort(), [1, 2]);
    });

    test('turning sync off and on again pushes the log again', () async {
      a.letGo.times = {1};
      await a.sync(drive);
      a.store.map.removeWhere((k, _) => k.startsWith('drive/'));
      drive.letGo = null;
      drive.letGoAt = null;
      await a.sync(drive);

      expect(drive.letGo, [1]);
    });

    test('an engine without a let-go store leaves the record alone', () async {
      drive.putLetGo([1], DateTime(2026, 5, 1));
      final engine = SyncEngine(
        backend: drive,
        entries: a.entries,
        media: a.media,
        state: PrefixedSyncStateStore(a.store, 'drive/'),
        hashes: PrefixedSyncStateStore(a.store, 'hash/'),
        deviceId: 'a',
        deviceName: 'a',
      );
      await engine.run();
      expect(drive.letGoPushes, isEmpty);
    });

    test('older apps skip the let-go record', () {
      final payload = letGoPayload([1, 2], DateTime.utc(2026, 5, 1));
      expect(payload, {
        'format': 2,
        'kind': 'letgo',
        'times': [1, 2],
        'updatedAt': '2026-05-01T00:00:00.000Z',
      });
      expect(SyncRecord.fromJson(jsonDecode(jsonEncode(payload))), isNull);
      final read = letGoFromPayload(jsonDecode(jsonEncode(payload)));
      expect(read!.times, [1, 2]);
      expect(read.updatedAt, DateTime.utc(2026, 5, 1));
    });

    test('a journal entry is not read as a let-go record', () {
      final record = SyncRecord(entry('e1', DateTime(2026, 5, 1)));
      expect(letGoFromPayload(jsonDecode(jsonEncode(record.toJson()))), isNull);
      expect(letGoFromPayload({'kind': 'letgo', 'times': 'x'}), isNull);
      expect(letGoRecordId, 'stats-letgo');
    });
  });

  group('people', () {
    Map<String, Object?> p(String name, int u, {bool deleted = false}) => {
      'name': name,
      'notes': '',
      'u': u,
      if (deleted) 'deleted': true,
    };

    test('two phones end with both people, newest edit kept', () async {
      a.people.people = {'p1': p('Sam', 10), 'p2': p('Jo', 5)};
      b.people.people = {'p1': p('Samantha', 20)};
      await a.sync(drive);
      await b.sync(drive);
      await a.sync(drive);

      expect(a.people.people['p1']!['name'], 'Samantha');
      expect(b.people.people.keys, containsAll(['p1', 'p2']));
      expect(drive.people!.keys, containsAll(['p1', 'p2']));
    });

    test('a deleted persona stays deleted on the other phone', () async {
      a.people.people = {'p1': p('Sam', 10)};
      await a.sync(drive);
      await b.sync(drive);
      b.people.people = {'p1': p('Sam', 30, deleted: true)};
      await b.sync(drive);
      await a.sync(drive);
      expect(a.people.people['p1']!['deleted'], isTrue);
    });

    test('no people record (older phones) changes nothing', () async {
      await a.sync(drive);
      expect(a.people.people, isEmpty);
      expect(drive.peoplePushes, isEmpty);
      expect(drive.people, isNull);
    });

    test('a run with nothing new pushes nothing', () async {
      a.people.people = {'p1': p('Sam', 10)};
      await a.sync(drive);
      await a.sync(drive);
      expect(drive.peoplePushes, hasLength(1));
    });
  });

  group('badges', () {
    test('two phones end with both badges, earliest time kept', () async {
      a.badges.earned = {'entries-1': 100};
      b.badges.earned = {'entries-1': 50, 'moods-1': 200};
      await a.sync(drive);
      await b.sync(drive);
      await a.sync(drive);

      const both = {'entries-1': 50, 'moods-1': 200};
      expect(a.badges.earned, both);
      expect(b.badges.earned, both);
      expect(drive.badges, both);
    });

    test('a run with nothing new pushes nothing', () async {
      a.badges.earned = {'entries-1': 100};
      drive.putBadges({'moods-1': 200}, DateTime(2026, 5, 1));
      await a.sync(drive);
      expect(drive.badgesPushes.single, {'entries-1': 100, 'moods-1': 200});

      await a.sync(drive);
      await a.sync(drive);

      expect(drive.badgesPushes, hasLength(1));
    });

    test('a phone with no badges pushes nothing', () async {
      await a.sync(drive);
      expect(drive.badgesPushes, isEmpty);
      expect(drive.badges, isNull);
    });

    test('a phone with nothing new does not echo the remote', () async {
      drive.putBadges({'entries-1': 100}, DateTime(2026, 5, 1));
      await b.sync(drive);

      expect(b.badges.earned, {'entries-1': 100});
      expect(drive.badgesPushes, isEmpty);
    });

    test('an earlier local time is pushed', () async {
      drive.putBadges({'entries-1': 100}, DateTime(2026, 5, 1));
      a.badges.earned = {'entries-1': 40};
      await a.sync(drive);

      expect(a.badges.earned, {'entries-1': 40});
      expect(drive.badges, {'entries-1': 40});
    });

    test('a new badge is pushed on the next run', () async {
      a.badges.earned = {'entries-1': 100};
      await a.sync(drive);
      a.badges.earned['moods-1'] = 200;
      await a.sync(drive);

      expect(drive.badges, {'entries-1': 100, 'moods-1': 200});
      expect(drive.badgesPushes, hasLength(2));
    });

    test('a lost remote copy is pushed again once after a full scan', () async {
      a.badges.earned = {'entries-1': 100};
      await a.sync(drive);

      drive.badges = null;
      drive.badgesAt = null;
      a.store.map.remove('drive/cursor');
      await a.sync(drive);
      await a.sync(drive);

      expect(drive.badgesPushes, hasLength(2));
      expect(drive.badges, {'entries-1': 100});
    });

    test('a remote copy missing local badges is pushed again', () async {
      a.badges.earned = {'entries-1': 100, 'moods-1': 200};
      await a.sync(drive);
      // * Another phone overwrote it with less (Drive keeps the last write).
      drive.badges = {'entries-1': 100};
      drive.badgesChangedAt = ++drive.version;
      await a.sync(drive);

      expect(drive.badges, {'entries-1': 100, 'moods-1': 200});
    });

    test('a phone with a slow clock still gets its badges stored', () async {
      a.badges.earned = {'entries-1': 100};
      await a.sync(drive);

      b.badges.earned = {'moods-1': 200};
      b.now = DateTime(2026, 5, 31, 12);
      await b.sync(drive);

      expect(drive.badges, {'entries-1': 100, 'moods-1': 200});
    });

    test('an engine without a badge store leaves the record alone', () async {
      drive.putBadges({'entries-1': 100}, DateTime(2026, 5, 1));
      final engine = SyncEngine(
        backend: drive,
        entries: a.entries,
        media: a.media,
        state: PrefixedSyncStateStore(a.store, 'drive/'),
        hashes: PrefixedSyncStateStore(a.store, 'hash/'),
        deviceId: 'a',
        deviceName: 'a',
      );
      await engine.run();
      expect(drive.badgesPushes, isEmpty);
    });

    test('older apps skip the badges record', () {
      final payload = badgesPayload({
        'entries-1': 100,
        'moods-1': 200,
      }, DateTime.utc(2026, 5, 1));
      expect(payload, {
        'format': 2,
        'kind': 'badges',
        'earned': {'entries-1': 100, 'moods-1': 200},
        'updatedAt': '2026-05-01T00:00:00.000Z',
      });
      final json = jsonDecode(jsonEncode(payload));
      expect(SyncRecord.fromJson(json), isNull);
      expect(letGoFromPayload(json), isNull);
      final read = badgesFromPayload(json);
      expect(read!.earned, {'entries-1': 100, 'moods-1': 200});
      expect(read.updatedAt, DateTime.utc(2026, 5, 1));
    });

    test('other records are not read as badges', () {
      final record = SyncRecord(entry('e1', DateTime(2026, 5, 1)));
      expect(
        badgesFromPayload(jsonDecode(jsonEncode(record.toJson()))),
        isNull,
      );
      final letGo = letGoPayload([1], DateTime.utc(2026, 5, 1));
      expect(badgesFromPayload(jsonDecode(jsonEncode(letGo))), isNull);
      expect(badgesFromPayload({'kind': 'badges', 'earned': 'x'}), isNull);
      expect(
        badgesFromPayload({
          'kind': 'badges',
          'earned': {'entries-1': 100, 'bad': 'x', 'worse': 1.5},
        })!.earned,
        {'entries-1': 100},
      );
      expect(badgesRecordId, 'stats-badges');
    });
  });

  group('media', () {
    test('uploads once per content and downloads by hash', () async {
      await a.addMedia('one.jpg', 'same photo');
      await a.addMedia('two.jpg', 'same photo');
      await a.write(entry('e1', DateTime(2026, 5, 1), images: ['one.jpg']));
      await a.write(entry('e2', DateTime(2026, 5, 1), images: ['two.jpg']));

      final report = await a.sync(drive);
      expect(report.uploaded, 1);
      expect(drive.mediaFiles.keys, [hashOf('same photo')]);
      expect(drive.record('e1')!.media, {'one.jpg': hashOf('same photo')});

      final pulled = await b.sync(drive);
      expect(pulled.downloaded, 2);
      expect(
        await b.media.file('two.jpg', SyncMediaKind.image).readAsString(),
        'same photo',
      );
      expect(b.entries.mediaChanges, 1);
    });

    test('an entry is not pushed until its media uploads', () async {
      await a.addMedia('p.jpg', 'photo');
      await a.write(entry('e1', DateTime(2026, 5, 1), images: ['p.jpg']));
      drive.failUploads.add('p.jpg');

      final first = await a.sync(drive);
      expect(first.failures.single.name, 'p.jpg');
      expect(drive.record('e1'), isNull);

      drive.failUploads.clear();
      await a.sync(drive);
      expect(drive.record('e1')!.media.keys, ['p.jpg']);
    });

    test('a failed download is retried on the next sync', () async {
      await a.addMedia('p.jpg', 'photo');
      await a.write(entry('e1', DateTime(2026, 5, 1), images: ['p.jpg']));
      await a.sync(drive);
      final bytes = drive.mediaFiles.remove(hashOf('photo'))!;

      final first = await b.sync(drive);
      expect(first.failures.single.name, 'p.jpg');
      expect(b.entries.get('e1'), isNotNull);

      drive.mediaFiles[hashOf('photo')] = bytes;
      final second = await b.sync(drive);
      expect(second.downloaded, 1);
    });

    test('a photo removed by the newer version is deleted here', () async {
      await a.addMedia('p.jpg', 'photo');
      await a.write(entry('e1', DateTime(2026, 5, 1), images: ['p.jpg']));
      await a.sync(drive);
      await b.sync(drive);
      final onB = b.media.file('p.jpg', SyncMediaKind.image);
      expect(await onB.exists(), isTrue);

      await a.write(entry('e1', DateTime(2026, 5, 2)));
      await a.sync(drive);
      await b.sync(drive);

      expect(await onB.exists(), isFalse);
    });

    test('unused media is removed from the backend after a week', () async {
      await a.addMedia('p.jpg', 'photo');
      await a.write(entry('e1', DateTime(2026, 5, 1), images: ['p.jpg']));
      await a.sync(drive);
      await a.write(entry('e1', DateTime(2026, 5, 2)));
      a.now = a.now.add(SyncEngine.mediaCleanupInterval);

      await a.sync(drive);

      expect(drive.mediaFiles, isEmpty);
    });
  });

  group('tombstones', () {
    Future<void> deleteOnA() async {
      await a.write(entry('e1', DateTime(2026, 1, 1)));
      await a.sync(drive);
      await b.sync(drive);
      await a.write(a.entries.get('e1')!..markDeleted(DateTime(2026, 1, 2)));
      await a.sync(drive);
    }

    test(
      'are purged everywhere once expired and seen by every device',
      () async {
        await deleteOnA();
        b.now = DateTime(2026, 3, 1);
        await b.sync(drive);

        a.now = DateTime(2026, 4, 1);
        await a.sync(drive);

        expect(a.entries.get('e1'), isNull);
        expect(drive.record('e1'), isNull);
      },
    );

    test('wait for a device that has not synced since the delete', () async {
      await deleteOnA();
      // * b last synced before the delete (at 2026-06-01, its default
      // * clock, is later, so move it back).
      drive.devices['b'] = SyncDevice(
        id: 'b',
        name: 'b',
        lastSyncAt: DateTime(2026, 1, 1, 12),
      );

      a.now = DateTime(2026, 4, 1);
      await a.sync(drive);

      expect(drive.record('e1'), isNotNull);
      expect(a.entries.get('e1'), isNotNull);
    });

    test('stop waiting for a device gone longer than the window', () async {
      await deleteOnA();
      drive.devices['b'] = SyncDevice(
        id: 'b',
        name: 'b',
        lastSyncAt: DateTime(2026, 1, 1, 12),
      );

      a.now = DateTime(
        2026,
        1,
        1,
      ).add(SyncEngine.deviceActiveWindow + const Duration(days: 2));
      await a.sync(drive);

      expect(drive.record('e1'), isNull);
    });
  });

  group('legacy backups', () {
    test('are merged, pushed in the new layout, then finished', () async {
      drive.legacy = [
        SyncRecord(entry('old', DateTime(2025, 1, 1), text: 'from v1')),
      ];

      await a.sync(drive);

      expect(a.entries.get('old')!.json, 'from v1');
      expect(drive.record('old')!.entry.json, 'from v1');
      expect(drive.legacyFinished, isTrue);
    });

    test('a newer local entry beats the legacy copy', () async {
      await a.write(entry('e1', DateTime(2026, 5, 1), text: 'phone'));
      drive.legacy = [SyncRecord(entry('e1', DateTime(2025, 1, 1)))];

      await a.sync(drive);

      expect(drive.record('e1')!.entry.json, 'phone');
    });
  });

  test(
    'an entry waits for its media before reaching a second backend',
    () async {
      final server = FakeBackend();
      await a.addMedia('p.jpg', 'photo');
      await a.write(entry('e1', DateTime(2026, 5, 1), images: ['p.jpg']));
      await a.sync(drive);
      final bytes = drive.mediaFiles.remove(hashOf('photo'))!;

      // * b got the entry from Drive but not the photo yet.
      await b.sync(drive);
      await b.sync(server, prefix: 'server/');
      expect(server.record('e1'), isNull);

      drive.mediaFiles[hashOf('photo')] = bytes;
      await b.sync(drive);
      await b.sync(server, prefix: 'server/');
      expect(server.record('e1')!.media.keys, ['p.jpg']);
      expect(server.mediaFiles.keys, [hashOf('photo')]);
    },
  );

  test('media gone for good no longer holds the entry back', () async {
    final server = FakeBackend();
    await a.addMedia('p.jpg', 'photo');
    await a.write(entry('e1', DateTime(2026, 5, 1), images: ['p.jpg']));
    await a.sync(drive);
    drive.mediaFiles.clear();
    drive.missingIsPermanent = true;

    await b.sync(drive); // * Download fails for good.
    await b.sync(server, prefix: 'server/');

    expect(server.record('e1')!.media, isEmpty);
  });

  test('two backends stay in step through the phone', () async {
    final server = FakeBackend();
    await a.write(entry('e1', DateTime(2026, 5, 1), text: 'on drive'));
    await a.sync(drive);
    // * b only syncs with the server and the drive; a only with drive.
    await b.sync(drive);
    await b.sync(server, prefix: 'server/');

    expect(server.record('e1')!.entry.json, 'on drive');

    await b.write(entry('e2', DateTime(2026, 5, 2), text: 'via b'));
    await b.sync(server, prefix: 'server/');
    await b.sync(drive);
    await a.sync(drive);

    expect(a.entries.get('e2')!.json, 'via b');
  });

  group('vault', () {
    VaultKeyRecord vaultRecord(
      String vaultId, {
      required DateTime createdAt,
      DateTime? updatedAt,
      String pin = 'wrapped-pin',
    }) => VaultKeyRecord(
      vaultId: vaultId,
      createdAt: createdAt,
      updatedAt: updatedAt ?? createdAt,
      pinSalt: List.filled(16, 1),
      pinIterations: 1000,
      pinWrapped: pin,
      recoveryWrapped: 'wrapped-recovery',
    );

    JournalModel stub(
      String id,
      DateTime updatedAt, {
      String sealed = 'v1:c2VhbGVk',
      List<String> images = const [],
    }) => JournalModel(
      id: id,
      timestamp: DateTime(2026, 1, 1),
      updatedAt: updatedAt,
      privacyLevel: 2,
      sealed: sealed,
      images: [...images],
    );

    test('a waiting entry is never pushed', () async {
      await a.write(entry('w', DateTime(2026, 5, 1))..privacyLevel = 1);
      await a.write(entry('p', DateTime(2026, 5, 1))..privacyLevel = 2);
      await a.write(entry('e', DateTime(2026, 5, 1)));

      await a.sync(drive);

      expect(drive.records.keys, ['e']);
    });

    test('the tombstone of a waiting entry is pushed', () async {
      // * An older version pushed it in plain before the vault existed.
      drive.putRecord(
        SyncRecord(entry('w', DateTime(2026, 4, 1))..privacyLevel = 1),
      );
      await a.sync(drive);
      a.entries.get('w')!.markDeleted(DateTime(2026, 5, 1));

      await a.sync(drive);

      expect(drive.record('w')!.entry.isDeleted, isTrue);
      expect(drive.record('w')!.entry.json, isNull);
    });

    test('a stub is pushed with its sealed field and enc media', () async {
      await a.addMedia('v_abc.cjm', 'sealed bytes');
      await a.write(stub('s', DateTime(2026, 5, 1), images: ['v_abc.cjm']));

      await a.sync(drive);
      await b.sync(drive);

      final got = b.entries.get('s')!;
      expect(got.isVaultStub, isTrue);
      expect(got.sealed, 'v1:c2VhbGVk');
      expect(got.images, ['v_abc.cjm']);
      expect(
        await b.media.file('v_abc.cjm', SyncMediaKind.image).readAsString(),
        'sealed bytes',
      );
    });

    test("an older version's empty level-2 record does not replace a stub, "
        'and the stub is pushed again', () async {
      await a.write(stub('s', DateTime(2026, 5, 1)));
      await a.sync(drive);
      // * An older version edited the stub: no `sealed`, later time.
      final old = entry('s', DateTime(2026, 5, 2), text: 'typed on top')
        ..privacyLevel = 2;
      drive.putRecord(SyncRecord(old));

      await a.sync(drive);

      final kept = a.entries.get('s')!;
      expect(kept.sealed, 'v1:c2VhbGVk');
      expect(
        kept.updatedAt,
        DateTime.fromMillisecondsSinceEpoch(
          syncMillis(DateTime(2026, 5, 2)) + 1,
        ),
      );
      expect(drive.record('s')!.entry.sealed, 'v1:c2VhbGVk');
      expect(drive.record('s')!.entry.json, isNull);
    });

    test("a phone without the stub skips an older version's empty level-2 "
        'record', () async {
      final old = entry('s', DateTime(2026, 5, 2), text: 'typed on top')
        ..privacyLevel = 2;
      drive.putRecord(SyncRecord(old));

      await b.sync(drive);

      expect(b.entries.get('s'), isNull);
      expect(drive.record('s')!.entry.json, 'typed on top');

      // * The phone with the stub sends it again; now it arrives.
      await a.write(stub('s', DateTime(2026, 5, 1)));
      await a.sync(drive);
      await b.sync(drive);
      expect(b.entries.get('s')!.isVaultStub, isTrue);
    });

    test("an older version's \"Make not private\" on a stub does not "
        'replace it, and the stub is pushed again', () async {
      await a.addMedia('v_abc.cjm', 'sealed bytes');
      await a.write(stub('s', DateTime(2026, 5, 1), images: ['v_abc.cjm']));
      await a.sync(drive);
      // * An older version showed the stub as an empty private entry and
      // * made it not private: level 0, no text, the .cjm name, later time.
      final old = JournalModel(
        id: 's',
        timestamp: DateTime(2026, 1, 1),
        updatedAt: DateTime(2026, 5, 2),
        images: ['v_abc.cjm'],
      );
      drive.putRecord(SyncRecord(old));

      await a.sync(drive);

      final kept = a.entries.get('s')!;
      expect(kept.isVaultStub, isTrue);
      expect(kept.sealed, 'v1:c2VhbGVk');
      expect(a.media.file('v_abc.cjm', SyncMediaKind.image).existsSync(), true);
      expect(drive.record('s')!.entry.sealed, 'v1:c2VhbGVk');
    });

    test("an older version's empty level-0 copy of a stub with no media does "
        'not replace it', () async {
      await a.write(stub('s', DateTime(2026, 5, 1)));
      await a.sync(drive);
      drive.putRecord(
        SyncRecord(
          JournalModel(
            id: 's',
            timestamp: DateTime(2026, 1, 1),
            updatedAt: DateTime(2026, 5, 2),
          ),
        ),
      );

      await a.sync(drive);

      expect(a.entries.get('s')!.isVaultStub, isTrue);
      expect(drive.record('s')!.entry.sealed, 'v1:c2VhbGVk');
    });

    test(
      'a phone without the stub skips a level-0 copy listing .cjm files',
      () async {
        drive.putRecord(
          SyncRecord(
            JournalModel(
              id: 's',
              timestamp: DateTime(2026, 1, 1),
              updatedAt: DateTime(2026, 5, 2),
              images: ['v_abc.cjm'],
            ),
          ),
        );

        await b.sync(drive);

        expect(b.entries.get('s'), isNull);
      },
    );

    test(
      'taking an entry out of the vault on another phone still arrives',
      () async {
        await a.write(stub('s', DateTime(2026, 5, 1)));
        await a.sync(drive);
        drive.putRecord(
          SyncRecord(entry('s', DateTime(2026, 5, 2), images: ['photo.jpg'])),
        );

        await a.sync(drive);

        final got = a.entries.get('s')!;
        expect(got.privacyLevel, 0);
        expect(got.json, 'hello');
      },
    );

    test(
      'a plain edit from another phone does not undo a move to the vault',
      () async {
        await a.write(entry('w', DateTime(2026, 5, 1), text: 'old text'));
        await a.sync(drive);
        // * Moved to the vault while locked: waiting, not pushed.
        final moved = a.entries.get('w')!
          ..privacyLevel = 1
          ..updatedAt = DateTime(2026, 5, 2);
        await a.write(moved);
        // * Another phone fixed a typo later, in plain.
        drive.putRecord(
          SyncRecord(entry('w', DateTime(2026, 5, 3), text: 'new text')),
        );

        await a.sync(drive);

        final got = a.entries.get('w')!;
        expect(got.waitingForVault, isTrue);
        expect(got.json, 'new text');
        expect(drive.record('w')!.entry.json, 'new text');
      },
    );

    test('a tombstone for a vault entry replaces the stub and drops its .cjm '
        'files', () async {
      await a.addMedia('v_abc.cjm', 'sealed bytes');
      await a.write(stub('s', DateTime(2026, 5, 1), images: ['v_abc.cjm']));
      await a.sync(drive);
      await b.sync(drive);
      expect(b.media.file('v_abc.cjm', SyncMediaKind.image).existsSync(), true);

      a.entries.get('s')!.markDeleted(DateTime(2026, 5, 3));
      await a.sync(drive);
      await b.sync(drive);

      final gone = b.entries.get('s')!;
      expect(gone.isDeleted, isTrue);
      expect(gone.isVaultStub, isFalse);
      expect(gone.sealed, isNull);
      expect(drive.record('s')!.entry.isDeleted, isTrue);
      // * The phone that deleted it drops the file itself (VaultEntries).
      expect(
        b.media.file('v_abc.cjm', SyncMediaKind.image).existsSync(),
        isFalse,
      );
    });

    test('the vault key is pushed before any stub', () async {
      a.vaultKey.record = vaultRecord('v1', createdAt: DateTime(2026, 5, 1));
      await a.write(stub('s', DateTime(2026, 5, 1)));

      await a.sync(drive);

      expect(drive.pushOrder, [vaultKeyRecordId, 's']);
      expect(drive.storedVaultKey!.vaultId, 'v1');

      // * Unchanged: not sent again.
      await a.sync(drive);
      expect(drive.vaultKeyPushes, 1);
    });

    test(
      'merging vault keys keeps the earliest vault and calls the store',
      () async {
        final earlier = vaultRecord('v-b', createdAt: DateTime(2026, 4, 1));
        final later = vaultRecord('v-a', createdAt: DateTime(2026, 5, 1));
        a.vaultKey.record = later;
        await a.sync(drive);
        b.vaultKey.record = earlier;
        // * b's clock is behind a's: its key must still land.
        b.now = DateTime(2026, 3, 1);

        await b.sync(drive);
        expect(b.vaultKey.written, isEmpty);
        expect(drive.storedVaultKey!.vaultId, 'v-b');

        await a.sync(drive);
        expect(a.vaultKey.written.single.vaultId, 'v-b');
        expect(drive.storedVaultKey!.vaultId, 'v-b');

        // * A phone with no vault takes it as it is.
        final c = Phone('c', root);
        await c.sync(drive);
        expect(c.vaultKey.record!.vaultId, 'v-b');
      },
    );

    test('the same vault with a newer PIN replaces the older copy', () async {
      final made = DateTime(2026, 4, 1);
      a.vaultKey.record = vaultRecord('v1', createdAt: made);
      await a.sync(drive);
      await b.sync(drive);
      b.vaultKey.record = vaultRecord(
        'v1',
        createdAt: made,
        updatedAt: DateTime(2026, 5, 1),
        pin: 'new-pin',
      );

      await b.sync(drive);
      await a.sync(drive);

      expect(a.vaultKey.record!.pinWrapped, 'new-pin');
      expect(drive.storedVaultKey!.pinWrapped, 'new-pin');
    });
  });
}
