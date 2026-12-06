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

  test('AppData written before fields 14-17 existed loads with defaults',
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

    // The defaulted lists must be growable so later code can add to them.
    data.addedMedia.add('a.png');
    expect(data.addedMedia, ['a.png']);
  });

  test('JournalModel written without favorite loads with favorite=false',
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
  });
}
