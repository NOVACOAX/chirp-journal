import 'package:client_information/client_information.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive/hive.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/user_model.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/shared/color_schemes.g.dart';
import 'package:chirp_journal/shared/theme_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

late Box<JournalModel> journalBox;
late Box<AppData> appDataBox;
late SharedPreferences sharedPreferences;
// late Box<UserModel> userDataBox;

ClientInformation? clientInformation;
// * Every live entry, newest first: entries waiting for the vault and
// * sealed vault stubs too (or, while the vault is unlocked, the opened
// * vault entries in place of their stubs). Use it for lookups by id and
// * the streak; check `hiddenByVault` before showing anything from it.
final RxList<JournalModel> allJournalEntries = <JournalModel>[].obs;

// * Live entries nothing hides (`!hiddenByVault`), no clips, newest first:
// * opened vault entries are in it only while the vault is unlocked.
// * Home, Media, Calendar and search read this.
final RxList<JournalModel> journalEntriesList = <JournalModel>[].obs;

/// Live One second a day clips, newest first. They are in
/// [allJournalEntries] (streaks, backup, `findEntry`) but never in
/// [journalEntriesList].
final RxList<JournalModel> clipEntriesList = <JournalModel>[].obs;

// * Bumped whenever the entry lists are rebuilt or a draft changes. Watch
// * this instead of one list when any entry, private or draft, may matter.
final RxInt entryRevision = 0.obs;

// * List of Maps with String keys and dynamic values, wrapped in an Rx list
final RxList<Map<String, dynamic>> compiledJournalEntriesList =
    <Map<String, dynamic>>[].obs;

// * Full-text search index over journalEntriesList, rebuilt in an isolate
// * shortly after the journal changes.
final RxList<SearchDocument> searchIndex = <SearchDocument>[].obs;

// * The theme choices from AppData. The app's theme rebuilds only when
// * this changes, not on every AppData write.
final Rx<ThemeSettings> themeSettings = const ThemeSettings().obs;

// * Single instance of AppData, wrapped in an Rx variable
final Rx<AppData> appData = AppData().obs;

// * Single instance of UserModel, wrapped in an Rx variable
final Rx<UserModel> userData = UserModel().obs;

// * String variable to hold the selected entry ID, wrapped in an Rx variable
final RxString selectedEntryId = ''.obs;

enum TimeFormatType { year, month, date, day, time }

enum MediaType { image, video, audio }

enum Filetype { image, video, audio, doc }

enum SearchType {
  favorite,
  label,
  place;

  String get name => toString().split('.').last;
}

enum ColorSchemes { green, red, blue }

enum FileSelectType {
  image,
  video,
  audio,
  file,
  photoCapture,
  media,
  videoCapture,
  audioCapture;

  String get name => toString().split('.').last;
}

enum JournalImportType {
  chirpJournal,
  dayOneJournal,
  journeyJournal,
  diaroJournal;

  String get name => toString().split('.').last;
}

enum SignupMethod {
  emailAndPassword,
  google;

  String get name => toString().split('.').last;
}

enum LoginMethod {
  emailAndPassword,
  google;

  String get name => toString().split('.').last;
}

enum JournalExportType {
  zip,
  pdf;

  String get name => toString().split('.').last;
}

enum EntryShareContentType {
  text,
  media,
  customImage;

  String get name => toString().split('.').last;
}

enum NewEntryPageType {
  home,
  media,
  calendar,
  map;

  String get name => toString().split('.').last;
}

enum NewEntryButtonType {
  floatingActionButton,
  calendarDateButton,
  notification,
  quickAction,
  prompt,
  share;

  String get name => toString().split('.').last;
}

final textTheme = TextTheme(
  displayLarge: TextStyle(fontFamily: GoogleFonts.poppins().fontFamily),
  displayMedium: TextStyle(fontFamily: GoogleFonts.poppins().fontFamily),
  displaySmall: TextStyle(fontFamily: GoogleFonts.poppins().fontFamily),
  headlineLarge: TextStyle(fontFamily: GoogleFonts.poppins().fontFamily),
  headlineMedium: TextStyle(fontFamily: GoogleFonts.poppins().fontFamily),
  headlineSmall: TextStyle(fontFamily: GoogleFonts.poppins().fontFamily),
  titleLarge: TextStyle(fontFamily: GoogleFonts.poppins().fontFamily),
  titleMedium: TextStyle(fontFamily: GoogleFonts.poppins().fontFamily),
  titleSmall: TextStyle(fontFamily: GoogleFonts.poppins().fontFamily),
  bodyLarge: TextStyle(fontFamily: GoogleFonts.inter().fontFamily),
  bodyMedium: TextStyle(fontFamily: GoogleFonts.inter().fontFamily),
  bodySmall: TextStyle(fontFamily: GoogleFonts.inter().fontFamily),
  labelLarge: TextStyle(fontFamily: GoogleFonts.inter().fontFamily),
  labelMedium: TextStyle(fontFamily: GoogleFonts.inter().fontFamily),
  labelSmall: TextStyle(fontFamily: GoogleFonts.inter().fontFamily),
);

final themeData = AppFunctions().updateLightThemeData(lightColorScheme());
final darkThemeData = AppFunctions().updateDarkThemeData(darkColorScheme());
