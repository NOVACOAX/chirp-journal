import 'package:hive/hive.dart';

part 'app_data_model.g.dart';

/// The `AppData` class is a HiveObject with fields for directory, dark mode status, streak count, user
/// email fetch count, user email fetch time, color scheme, and last sync time.
@HiveType(typeId: 1)
class AppData extends HiveObject {
  @HiveField(0)
  String? directory;

  @HiveField(1)
  bool isDarkMode = true;

  @HiveField(2)
  int streak = 0;

  @HiveField(3)
  int userEmailFetch = 0;

  @HiveField(4)
  DateTime? userEmailFetchTime;

  @HiveField(5)
  String colorScheme = 'ColorSchemes.green';

  @HiveField(7)
  DateTime? lastSync;

  @HiveField(8)
  bool security = false;

  @HiveField(9)
  String? gAccessToken;

  @HiveField(10)
  String? gIdToken;

  @HiveField(11)
  String? backupEmail;

  @HiveField(12)
   DateTime? lastDriveBackup;

  @HiveField(13)
   DateTime? lastLocalUpdate;

  @HiveField(14)
   List<String> deletedMedia = [];

  @HiveField(15)
   List<String> addedMedia = [];

  @HiveField(16)
   bool performingBackup = false;

  @HiveField(17)
   bool performingRestore = false;
}
