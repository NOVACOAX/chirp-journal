// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'journal_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class JournalModelAdapter extends TypeAdapter<JournalModel> {
  @override
  final int typeId = 0;

  @override
  JournalModel read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return JournalModel(
      id: fields[0] as String?,
      json: fields[1] as String?,
      images: (fields[2] as List?)?.cast<String>(),
      videos: (fields[3] as List?)?.cast<String>(),
      audio: (fields[4] as List?)?.cast<String>(),
      labels: (fields[5] as List?)?.cast<String>(),
      latitude: fields[6] as double?,
      longitude: fields[7] as double?,
      address: fields[8] as String?,
      timestamp: fields[9] as DateTime?,
      lastBackup: fields[10] as DateTime?,
      favorite: fields[11] == null ? false : fields[11] as bool,
      localChanges: fields[12] as bool?,
      updatedAt: fields[13] as DateTime?,
      deletedAt: fields[14] as DateTime?,
      mood: fields[15] as int?,
      pinned: fields[16] == null ? false : fields[16] as bool,
      backgroundId: fields[17] as String?,
      promptId: fields[18] as String?,
      privacyLevel: fields[19] == null ? 0 : fields[19] as int,
      feelings: fields[20] == null ? [] : (fields[20] as List).cast<String>(),
      kind: fields[21] as String?,
      people: fields[22] == null ? [] : (fields[22] as List).cast<String>(),
      sealed: fields[23] as String?,
      updateDays: fields[24] == null ? [] : (fields[24] as List).cast<int>(),
    );
  }

  @override
  void write(BinaryWriter writer, JournalModel obj) {
    writer
      ..writeByte(25)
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
      ..write(obj.localChanges)
      ..writeByte(13)
      ..write(obj.updatedAt)
      ..writeByte(14)
      ..write(obj.deletedAt)
      ..writeByte(15)
      ..write(obj.mood)
      ..writeByte(16)
      ..write(obj.pinned)
      ..writeByte(17)
      ..write(obj.backgroundId)
      ..writeByte(18)
      ..write(obj.promptId)
      ..writeByte(19)
      ..write(obj.privacyLevel)
      ..writeByte(20)
      ..write(obj.feelings)
      ..writeByte(21)
      ..write(obj.kind)
      ..writeByte(22)
      ..write(obj.people)
      ..writeByte(23)
      ..write(obj.sealed)
      ..writeByte(24)
      ..write(obj.updateDays);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is JournalModelAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
