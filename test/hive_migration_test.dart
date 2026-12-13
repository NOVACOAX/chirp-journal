import 'dart:io';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';

/// Writes an `AppData` record the way builds before HiveFields 14-17 existed
/// did. Reading this with the current adapter used to crash at startup with
/// `type 'Null' is not a subtype of type 'List<dynamic>' in type cast`.
class _LegacyAppDataAdapter extends TypeAdapter<AppData> {
  @override
  final int typeId = 1;

  @override
  AppData read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, AppData obj) {
    writer
      ..writeByte(3)
      ..writeByte(0)
      ..write('/legacy/dir')
      ..writeByte(2)
      ..write(4)
      ..writeByte(13)
      ..write(DateTime(2024, 1, 1));
  }
}

/// Writes a `JournalModel` record without the `favorite` field (11).
class _LegacyJournalAdapter extends TypeAdapter<JournalModel> {
  @override
  final int typeId = 0;

  @override
  JournalModel read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, JournalModel obj) {
    writer
      ..writeByte(2)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(9)
      ..write(obj.timestamp);
  }
}

/// Writes a `JournalModel` record exactly as the adapter did before fields
/// 13-19 existed (fields 0-12 only).
class _PrePhase1JournalAdapter extends TypeAdapter<JournalModel> {
  @override
  final int typeId = 0;

  @override
  JournalModel read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, JournalModel obj) {
    writer
      ..writeByte(13)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(1)
      ..write(obj.json)
      ..writeByte(2)
      ..write(obj.images)
      ..writeByte(3)
      ..write(obj.videos)
      ..writeByte(4)
      ..write(obj.audio)
      ..writeByte(5)
      ..write(obj.labels)
      ..writeByte(6)
      ..write(obj.latitude)
      ..writeByte(7)
      ..write(obj.longitude)
      ..writeByte(8)
      ..write(obj.address)
      ..writeByte(9)
      ..write(obj.timestamp)
      ..writeByte(10)
      ..write(obj.lastBackup)
      ..writeByte(11)
      ..write(obj.favorite)
      ..writeByte(12)
      ..write(obj.localChanges);
  }
}

/// Writes a `JournalModel` record as builds did before field 20 (`feelings`)
/// existed: it has a mood and a privacy level but no feelings.
class _Pre20JournalAdapter extends TypeAdapter<JournalModel> {
  @override
  final int typeId = 0;

  @override
  JournalModel read(BinaryReader reader) => throw UnimplementedError();

  @override
  void write(BinaryWriter writer, JournalModel obj) {
    writer
      ..writeByte(3)
      ..writeByte(0)
      ..write(obj.id)
      ..writeByte(15)
      ..write(obj.mood)
      ..writeByte(19)
      ..write(obj.privacyLevel);
  }
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('hive_migration_test');
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
    await Hive.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test(
    'AppData written before fields 14-17 existed loads with defaults',
    () async {
      Hive.init(tempDir.path);
      Hive.registerAdapter(_LegacyAppDataAdapter(), override: true);
      final legacyBox = await Hive.openBox<AppData>('AppData');
      await legacyBox.put('user_data', AppData());
      await legacyBox.close();

      Hive.registerAdapter(AppDataAdapter(), override: true);
      final box = await Hive.openBox<AppData>('AppData');
      final data = box.get('user_data')!;

      expect(data.directory, '/legacy/dir');
      expect(data.streak, 4);
      expect(data.lastLocalUpdate, DateTime(2024, 1, 1));
      expect(data.deletedMedia, isEmpty);
      expect(data.addedMedia, isEmpty);
      expect(data.performingBackup, isFalse);
      expect(data.performingRestore, isFalse);
      expect(data.security, isFalse);
      expect(data.isDarkMode, isTrue);
      expect(data.colorScheme, 'ColorSchemes.green');
      expect(data.themeMode, 'system');
      expect(data.followSystemColors, isTrue);
      expect(data.customSeedColor, isNull);
      expect(data.askMoodOnNewEntry, isTrue);
      expect(data.saveLocation, isFalse);
      expect(data.lookUpPlaceNames, isTrue);

      // The defaulted lists must be growable so later code can add to them.
      data.addedMedia.add('a.png');
      expect(data.addedMedia, ['a.png']);
    },
  );

  test(
    'JournalModel written without favorite loads with favorite=false',
    () async {
      Hive.init(tempDir.path);
      Hive.registerAdapter(_LegacyJournalAdapter(), override: true);
      final legacyBox = await Hive.openBox<JournalModel>('journal');
      await legacyBox.put(
        'e1',
        JournalModel(id: 'e1', timestamp: DateTime(2024, 2, 2)),
      );
      await legacyBox.close();

      Hive.registerAdapter(JournalModelAdapter(), override: true);
      final box = await Hive.openBox<JournalModel>('journal');
      final entry = box.get('e1')!;

      expect(entry.id, 'e1');
      expect(entry.timestamp, DateTime(2024, 2, 2));
      expect(entry.favorite, isFalse);
    },
  );

  test(
    'JournalModel written before fields 13-19 existed loads with defaults',
    () async {
      Hive.init(tempDir.path);
      Hive.registerAdapter(_PrePhase1JournalAdapter(), override: true);
      final legacyBox = await Hive.openBox<JournalModel>('journal');
      await legacyBox.put(
        'e1',
        JournalModel(
          id: 'e1',
          json: '[{"insert":"hi\\n"}]',
          images: ['a.jpg'],
          labels: ['trip'],
          latitude: 1.5,
          longitude: 2.5,
          address: 'Somewhere',
          timestamp: DateTime(2024, 3, 3),
          favorite: true,
        ),
      );
      await legacyBox.close();

      Hive.registerAdapter(JournalModelAdapter(), override: true);
      final box = await Hive.openBox<JournalModel>('journal');
      final entry = box.get('e1')!;

      expect(entry.images, ['a.jpg']);
      expect(entry.labels, ['trip']);
      expect(entry.favorite, isTrue);
      expect(entry.updatedAt, DateTime(2024, 3, 3));
      expect(entry.deletedAt, isNull);
      expect(entry.isDeleted, isFalse);
      expect(entry.mood, isNull);
      expect(entry.pinned, isFalse);
      expect(entry.backgroundId, isNull);
      expect(entry.promptId, isNull);
      expect(entry.privacyLevel, 0);
      expect(entry.feelings, isEmpty);
    },
  );

  test(
    'JournalModel written without field 20 reads back with empty feelings',
    () async {
      Hive.init(tempDir.path);
      Hive.registerAdapter(_Pre20JournalAdapter(), override: true);
      final legacyBox = await Hive.openBox<JournalModel>('journal');
      await legacyBox.put('e1', JournalModel(id: 'e1', mood: 4));
      await legacyBox.close();

      Hive.registerAdapter(JournalModelAdapter(), override: true);
      final box = await Hive.openBox<JournalModel>('journal');
      final entry = box.get('e1')!;

      expect(entry.mood, 4);
      expect(entry.feelings, isEmpty);

      // The defaulted list must be growable so later code can add to it.
      entry.feelings.add('calm');
      expect(entry.feelings, ['calm']);
    },
  );

  test('AppData without field 21 reads askMoodOnNewEntry as true', () async {
    Hive.init(tempDir.path);
    Hive.registerAdapter(_LegacyAppDataAdapter(), override: true);
    final legacyBox = await Hive.openBox<AppData>('AppData');
    await legacyBox.put('user_data', AppData());
    await legacyBox.close();

    Hive.registerAdapter(AppDataAdapter(), override: true);
    final box = await Hive.openBox<AppData>('AppData');
    expect(box.get('user_data')!.askMoodOnNewEntry, isTrue);
  });

  test('AppData without field 22 reads moodBackgrounds as true', () async {
    Hive.init(tempDir.path);
    Hive.registerAdapter(_LegacyAppDataAdapter(), override: true);
    final legacyBox = await Hive.openBox<AppData>('AppData');
    await legacyBox.put('user_data', AppData());
    await legacyBox.close();

    Hive.registerAdapter(AppDataAdapter(), override: true);
    final box = await Hive.openBox<AppData>('AppData');
    expect(box.get('user_data')!.moodBackgrounds, isTrue);
  });

  test('AppData without field 23 reads showDailyPrompt as true', () async {
    Hive.init(tempDir.path);
    Hive.registerAdapter(_LegacyAppDataAdapter(), override: true);
    final legacyBox = await Hive.openBox<AppData>('AppData');
    await legacyBox.put('user_data', AppData());
    await legacyBox.close();

    Hive.registerAdapter(AppDataAdapter(), override: true);
    final box = await Hive.openBox<AppData>('AppData');
    expect(box.get('user_data')!.showDailyPrompt, isTrue);
  });

  test('JournalModel with no timestamp gets an epoch updatedAt', () async {
    Hive.init(tempDir.path);
    Hive.registerAdapter(_PrePhase1JournalAdapter(), override: true);
    final legacyBox = await Hive.openBox<JournalModel>('journal');
    await legacyBox.put('e1', JournalModel(id: 'e1'));
    await legacyBox.close();

    Hive.registerAdapter(JournalModelAdapter(), override: true);
    final box = await Hive.openBox<JournalModel>('journal');
    expect(
      box.get('e1')!.updatedAt,
      DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  });

  test(
    'JournalModel written before fields 21-22 reads as a normal entry',
    () async {
      Hive.init(tempDir.path);
      Hive.registerAdapter(_Pre20JournalAdapter(), override: true);
      final legacyBox = await Hive.openBox<JournalModel>('journal');
      await legacyBox.put('e1', JournalModel(id: 'e1', mood: 4));
      await legacyBox.close();

      Hive.registerAdapter(JournalModelAdapter(), override: true);
      final box = await Hive.openBox<JournalModel>('journal');
      final entry = box.get('e1')!;

      expect(entry.kind, isNull);
      expect(entry.isRant, isFalse);
      expect(entry.people, isEmpty);
      expect(entry.isPrivate, isFalse);

      // The defaulted list must be growable so later code can add to it.
      entry.people.add('Sam');
      expect(entry.people, ['Sam']);
    },
  );

  test('AppData without fields 24-25 reads the private settings off', () async {
    Hive.init(tempDir.path);
    Hive.registerAdapter(_LegacyAppDataAdapter(), override: true);
    final legacyBox = await Hive.openBox<AppData>('AppData');
    await legacyBox.put('user_data', AppData());
    await legacyBox.close();

    Hive.registerAdapter(AppDataAdapter(), override: true);
    final box = await Hive.openBox<AppData>('AppData');
    final data = box.get('user_data')!;
    expect(data.alwaysPrivateRants, isFalse);
    expect(data.alwaysPrivateTea, isFalse);
  });

  test('AppData private settings survive a write and read', () async {
    Hive.init(tempDir.path);
    Hive.registerAdapter(AppDataAdapter(), override: true);
    final box = await Hive.openBox<AppData>('AppData');
    await box.put(
      'user_data',
      AppData()
        ..alwaysPrivateRants = true
        ..alwaysPrivateTea = true,
    );
    await box.close();

    final reopened = await Hive.openBox<AppData>('AppData');
    final data = reopened.get('user_data')!;
    expect(data.alwaysPrivateRants, isTrue);
    expect(data.alwaysPrivateTea, isTrue);
  });

  test('JournalModel fields 13-22 survive a write and read', () async {
    Hive.init(tempDir.path);
    Hive.registerAdapter(JournalModelAdapter(), override: true);
    final box = await Hive.openBox<JournalModel>('journal');
    await box.put(
      'e1',
      JournalModel(
        id: 'e1',
        timestamp: DateTime(2024, 1, 1),
        updatedAt: DateTime(2024, 5, 5),
        deletedAt: DateTime(2024, 6, 6),
        mood: 3,
        pinned: true,
        backgroundId: 'bg-1',
        promptId: 'prompt-1',
        privacyLevel: 2,
        feelings: ['calm', 'tired'],
        kind: 'rant',
        people: ['Sam'],
      ),
    );
    await box.put('e2', JournalModel(id: 'e2', kind: 'diary'));
    await box.close();

    final reopened = await Hive.openBox<JournalModel>('journal');
    final entry = reopened.get('e1')!;
    expect(entry.updatedAt, DateTime(2024, 5, 5));
    expect(entry.deletedAt, DateTime(2024, 6, 6));
    expect(entry.mood, 3);
    expect(entry.pinned, isTrue);
    expect(entry.backgroundId, 'bg-1');
    expect(entry.promptId, 'prompt-1');
    expect(entry.privacyLevel, 2);
    expect(entry.feelings, ['calm', 'tired']);
    expect(entry.kind, 'rant');
    expect(entry.isRant, isTrue);
    expect(entry.people, ['Sam']);
    // A kind this build doesn't know is kept as it was.
    expect(reopened.get('e2')!.kind, 'diary');
  });

  test('a record from before field 23 reads as no stub', () async {
    Hive.init(tempDir.path);
    Hive.registerAdapter(_Pre20JournalAdapter(), override: true);
    final legacyBox = await Hive.openBox<JournalModel>('journal');
    await legacyBox.put('e1', JournalModel(id: 'e1', privacyLevel: 2));
    await legacyBox.close();

    Hive.registerAdapter(JournalModelAdapter(), override: true);
    final box = await Hive.openBox<JournalModel>('journal');
    final entry = box.get('e1')!;
    expect(entry.sealed, isNull);
    expect(entry.updateDays, isEmpty);
    expect(entry.isVaultStub, isFalse);
    expect(entry.inVault, isTrue);

    // The defaulted list must be growable so later code can add to it.
    entry.updateDays.add(20261213);
    expect(entry.updateDays, [20261213]);
  });

  test('sealed and updateDays survive a Hive round trip', () async {
    Hive.init(tempDir.path);
    Hive.registerAdapter(JournalModelAdapter(), override: true);
    final box = await Hive.openBox<JournalModel>('journal');
    await box.put(
      'e1',
      JournalModel(
        id: 'e1',
        privacyLevel: 2,
        sealed: 'vault-1:abc',
        updateDays: [20261201, 20261203],
      ),
    );
    await box.close();

    final reopened = await Hive.openBox<JournalModel>('journal');
    final entry = reopened.get('e1')!;
    expect(entry.sealed, 'vault-1:abc');
    expect(entry.updateDays, [20261201, 20261203]);
    expect(entry.isVaultStub, isTrue);
    expect(entry.hiddenByVault, isTrue);
  });

  test('AppData without field 28 locks the vault after 5 minutes', () async {
    Hive.init(tempDir.path);
    Hive.registerAdapter(_LegacyAppDataAdapter(), override: true);
    final legacyBox = await Hive.openBox<AppData>('AppData');
    await legacyBox.put('user_data', AppData());
    await legacyBox.close();

    Hive.registerAdapter(AppDataAdapter(), override: true);
    final box = await Hive.openBox<AppData>('AppData');
    expect(box.get('user_data')!.vaultLockMinutes, 5);
  });

  test('vault getters follow the privacy level', () {
    expect(JournalModel(id: 'a').hiddenByVault, isFalse);
    expect(JournalModel(id: 'a', privacyLevel: 1).waitingForVault, isTrue);
    expect(JournalModel(id: 'a', privacyLevel: 1).hiddenByVault, isTrue);
    expect(JournalModel(id: 'a', privacyLevel: 1).inVault, isFalse);
    // An opened vault entry (no sealed) is in the vault but not hidden.
    final opened = JournalModel(id: 'a', privacyLevel: 2);
    expect(opened.inVault, isTrue);
    expect(opened.isVaultStub, isFalse);
    expect(opened.hiddenByVault, isFalse);
  });
}
