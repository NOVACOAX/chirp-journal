import 'package:hive/hive.dart';

part 'app_data_model.g.dart';

/// The `AppData` class is a HiveObject with fields for directory, dark mode status, streak count, user
/// email fetch count, user email fetch time, color scheme, and last sync time.
@HiveType(typeId: 1)
class AppData extends HiveObject {
  @HiveField(0)
  String? directory;

  @HiveField(1, defaultValue: true)
  bool isDarkMode = true;

  @HiveField(2, defaultValue: 0)
  int streak = 0;

  @HiveField(3, defaultValue: 0)
  int userEmailFetch = 0;

  @HiveField(4)
  DateTime? userEmailFetchTime;

  @HiveField(5, defaultValue: 'ColorSchemes.green')
  String colorScheme = 'ColorSchemes.green';

  @HiveField(7)
  DateTime? lastSync;

  @HiveField(8, defaultValue: false)
  bool security = false;

  // * Fields 9, 10 and 12-17 belonged to the single-file Drive backup and
  // * are unused since sync (Phase 2). They stay so old records still read;
  // * never reuse their numbers.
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

  @HiveField(14, defaultValue: <String>[])
  List<String> deletedMedia = [];

  @HiveField(15, defaultValue: <String>[])
  List<String> addedMedia = [];

  @HiveField(16, defaultValue: false)
  bool performingBackup = false;

  @HiveField(17, defaultValue: false)
  bool performingRestore = false;

  /// 'system', 'light' or 'dark'. Replaces [isDarkMode], which was never
  /// applied.
  @HiveField(18, defaultValue: 'system')
  String themeMode = 'system';

  /// Use the phone's colors (Material You) when the phone has them.
  @HiveField(19, defaultValue: true)
  bool followSystemColors = true;

  /// ARGB seed used when [colorScheme] is 'custom'.
  @HiveField(20)
  int? customSeedColor;

  /// Show the mood sheet when a new entry is started.
  @HiveField(21, defaultValue: true)
  bool askMoodOnNewEntry = true;

  /// Draw mood doodles behind entries.
  @HiveField(22, defaultValue: true)
  bool moodBackgrounds = true;

  /// Show today's writing prompt at the top of Home.
  @HiveField(23, defaultValue: true)
  bool showDailyPrompt = true;

  /// Make every new rant private.
  @HiveField(24, defaultValue: false)
  bool alwaysPrivateRants = false;

  /// Make every new tea entry private.
  @HiveField(25, defaultValue: false)
  bool alwaysPrivateTea = false;

  /// Save where the writer is on new entries, and fill a missing place
  /// from added photos. Off until the writer turns it on.
  @HiveField(26, defaultValue: false)
  bool saveLocation = false;

  /// Turn coordinates into a place name with the phone's geocoder (on
  /// Android that asks Google). Off keeps coordinates and typed names only.
  @HiveField(27, defaultValue: true)
  bool lookUpPlaceNames = true;

  /// Lock the vault after this many minutes without a touch: 1, 5 or 15.
  @HiveField(28, defaultValue: 5)
  int vaultLockMinutes = 5;
}
