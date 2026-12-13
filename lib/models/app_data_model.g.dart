// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_data_model.dart';

// **************************************************************************
// TypeAdapterGenerator
// **************************************************************************

class AppDataAdapter extends TypeAdapter<AppData> {
  @override
  final int typeId = 1;

  @override
  AppData read(BinaryReader reader) {
    final numOfFields = reader.readByte();
    final fields = <int, dynamic>{
      for (int i = 0; i < numOfFields; i++) reader.readByte(): reader.read(),
    };
    return AppData()
      ..directory = fields[0] as String?
      ..isDarkMode = fields[1] == null ? true : fields[1] as bool
      ..streak = fields[2] == null ? 0 : fields[2] as int
      ..userEmailFetch = fields[3] == null ? 0 : fields[3] as int
      ..userEmailFetchTime = fields[4] as DateTime?
      ..colorScheme =
          fields[5] == null ? 'ColorSchemes.green' : fields[5] as String
      ..lastSync = fields[7] as DateTime?
      ..security = fields[8] == null ? false : fields[8] as bool
      ..gAccessToken = fields[9] as String?
      ..gIdToken = fields[10] as String?
      ..backupEmail = fields[11] as String?
      ..lastDriveBackup = fields[12] as DateTime?
      ..lastLocalUpdate = fields[13] as DateTime?
      ..deletedMedia =
          fields[14] == null ? [] : (fields[14] as List).cast<String>()
      ..addedMedia =
          fields[15] == null ? [] : (fields[15] as List).cast<String>()
      ..performingBackup = fields[16] == null ? false : fields[16] as bool
      ..performingRestore = fields[17] == null ? false : fields[17] as bool
      ..themeMode = fields[18] == null ? 'system' : fields[18] as String
      ..followSystemColors = fields[19] == null ? true : fields[19] as bool
      ..customSeedColor = fields[20] as int?
      ..askMoodOnNewEntry = fields[21] == null ? true : fields[21] as bool
      ..moodBackgrounds = fields[22] == null ? true : fields[22] as bool
      ..showDailyPrompt = fields[23] == null ? true : fields[23] as bool
      ..alwaysPrivateRants = fields[24] == null ? false : fields[24] as bool
      ..alwaysPrivateTea = fields[25] == null ? false : fields[25] as bool
      ..saveLocation = fields[26] == null ? false : fields[26] as bool
      ..lookUpPlaceNames = fields[27] == null ? true : fields[27] as bool
      ..vaultLockMinutes = fields[28] == null ? 5 : fields[28] as int;
  }

  @override
  void write(BinaryWriter writer, AppData obj) {
    writer
      ..writeByte(28)
      ..writeByte(0)
      ..write(obj.directory)
      ..writeByte(1)
      ..write(obj.isDarkMode)
      ..writeByte(2)
      ..write(obj.streak)
      ..writeByte(3)
      ..write(obj.userEmailFetch)
      ..writeByte(4)
      ..write(obj.userEmailFetchTime)
      ..writeByte(5)
      ..write(obj.colorScheme)
      ..writeByte(7)
      ..write(obj.lastSync)
      ..writeByte(8)
      ..write(obj.security)
      ..writeByte(9)
      ..write(obj.gAccessToken)
      ..writeByte(10)
      ..write(obj.gIdToken)
      ..writeByte(11)
      ..write(obj.backupEmail)
      ..writeByte(12)
      ..write(obj.lastDriveBackup)
      ..writeByte(13)
      ..write(obj.lastLocalUpdate)
      ..writeByte(14)
      ..write(obj.deletedMedia)
      ..writeByte(15)
      ..write(obj.addedMedia)
      ..writeByte(16)
      ..write(obj.performingBackup)
      ..writeByte(17)
      ..write(obj.performingRestore)
      ..writeByte(18)
      ..write(obj.themeMode)
      ..writeByte(19)
      ..write(obj.followSystemColors)
      ..writeByte(20)
      ..write(obj.customSeedColor)
      ..writeByte(21)
      ..write(obj.askMoodOnNewEntry)
      ..writeByte(22)
      ..write(obj.moodBackgrounds)
      ..writeByte(23)
      ..write(obj.showDailyPrompt)
      ..writeByte(24)
      ..write(obj.alwaysPrivateRants)
      ..writeByte(25)
      ..write(obj.alwaysPrivateTea)
      ..writeByte(26)
      ..write(obj.saveLocation)
      ..writeByte(27)
      ..write(obj.lookUpPlaceNames)
      ..writeByte(28)
      ..write(obj.vaultLockMinutes);
  }

  @override
  int get hashCode => typeId.hashCode;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppDataAdapter &&
          runtimeType == other.runtimeType &&
          typeId == other.typeId;
}
