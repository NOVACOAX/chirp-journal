import 'dart:async';

import 'package:chirp_journal/config/quick_actions.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/entry_media.dart';
import 'package:chirp_journal/services/home_rows.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/notification_planner.dart';
import 'package:chirp_journal/services/streak_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/screens/journal/journal_page.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:chirp_journal/widgets/clips/add_clip_sheet.dart';
import 'package:chirp_journal/widgets/new_entry_sheet.dart';
import 'package:chirp_journal/services/places.dart';

/// Actions started from outside the app's own screens: notification taps
/// and home-screen quick actions.
///
/// On a cold start these arrive before the journal is open, so the last one
/// is held until [journalReady] is called.
class AppActions {
  AppActions._();

  /// Opens the One second a day add sheet for a day; replaced in tests.
  @visibleForTesting
  static Future<bool> Function(DateTime day) addClip = showAddClipSheet;

  static String? _pending;
  static String? _lastAction;
  static DateTime? _lastAt;

  static void handle(String action) {
    if (kDebugMode) {
      print('AppActions.handle($action)');
    }
    // * On a cold start the Android quick_actions plugin delivers the same
    // * shortcut twice (on attach and from getLaunchAction). Drop the repeat.
    final now = DateTime.now();
    if (action == _lastAction &&
        _lastAt != null &&
        now.difference(_lastAt!) < const Duration(seconds: 2)) {
      return;
    }
    _lastAction = action;
    _lastAt = now;
    _pending = action;
    _flush();
  }

  /// Called by [JournalEntriesController] once the journal box is open.
  static void journalReady() => _flush();

  static void _flush() {
    final action = _pending;
    if (action == null || !Get.isRegistered<JournalEntriesController>()) {
      return;
    }
    _pending = null;
    // * Let the home screen build first.
    WidgetsBinding.instance.addPostFrameCallback((_) => _run(action));
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  static Future<void> _run(String action) async {
    final promptId = promptIdFromPayload(action);
    if (promptId != null) {
      if (promptById(promptId) != null) {
        await startEntryFromPrompt(
          promptId,
          button: NewEntryButtonType.notification,
        );
      } else {
        await newEntry(button: NewEntryButtonType.notification);
      }
      return;
    }
    switch (action) {
      case newEntryPayload:
        await newEntry(button: NewEntryButtonType.notification);
      case onThisDayPayload:
        openOnThisDay();
      case quickNewEntry:
        await newEntry(button: NewEntryButtonType.quickAction);
      case quickNewPhotoEntry:
        await newMediaEntry(FileSelectType.photoCapture);
      case quickNewVideoEntry:
        await newMediaEntry(FileSelectType.video);
      case quickNewVoiceEntry:
        await newMediaEntry(FileSelectType.audioCapture);
      case quickNewRant:
        await startEntry(
          NewEntryKind.rant,
          button: NewEntryButtonType.quickAction,
        );
      case quickNewTea:
        await startEntry(
          NewEntryKind.tea,
          button: NewEntryButtonType.quickAction,
        );
      case clipReminderPayload || quickTodaysClip:
        final now = DateTime.now();
        await addClip(DateTime(now.year, now.month, now.day));
    }
  }

  /// Captures media first and only then creates the entry, so cancelling
  /// the camera or recorder leaves no empty entry behind.
  static Future<void> newMediaEntry(FileSelectType source) async {
    final media = await captureMedia(source);
    if (media.isEmpty) return;
    final entry = JournalModel(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      timestamp: DateTime.now(),
    );
    attachMedia(entry, media);
    NewEntries.mark(entry.id!);
    await JournalEntriesController.instance.saveEntriesToLocalStorage(entry);
    unawaited(_placeNewMediaEntry(entry, media));
    selectedEntryId.value = entry.id!;
    Analytics.logEntryCreate(
      page: NewEntryPageType.home,
      buttonClicked: NewEntryButtonType.quickAction,
    );
  }

  /// Creates an empty entry dated [day], at this hour and minute as the
  /// calendar does, and opens it over the current screen. For writing about
  /// a missed day, or today, from a streak moment. Returns once the editor
  /// has closed.
  static Future<void> newEntryOn(DateTime day) async {
    final now = StreakService.instance.clock();
    final entry = JournalModel(
      id: now.microsecondsSinceEpoch.toString(),
      timestamp: DateTime(day.year, day.month, day.day, now.hour, now.minute),
    );
    NewEntries.mark(entry.id!);
    await JournalEntriesController.instance.saveEntriesToLocalStorage(entry);
    await openEntry(entry.id!);
  }

  /// Creates an empty entry and opens it, like the + button does.
  static Future<JournalModel> newEntry({
    required NewEntryButtonType button,
  }) async {
    final entry = JournalModel(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      timestamp: DateTime.now(),
    );
    NewEntries.mark(entry.id!);
    await JournalEntriesController.instance.saveEntriesToLocalStorage(entry);
    unawaited(Places.instance.stampNew(entry.id!));
    selectedEntryId.value = entry.id!;
    Analytics.logEntryCreate(
      page: NewEntryPageType.home,
      buttonClicked: button,
    );
    return entry;
  }

  /// Creates an entry that starts from prompt [promptId] and opens it.
  /// With [overCurrentScreen] it opens on top of the current screen (for
  /// screens pushed over Home, like the prompt library); otherwise it opens
  /// the way the + button does.
  static Future<JournalModel> startEntryFromPrompt(
    String promptId, {
    required NewEntryButtonType button,
    bool overCurrentScreen = false,
  }) async {
    final entry = JournalModel(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      timestamp: DateTime.now(),
      promptId: promptId,
    );
    NewEntries.mark(entry.id!);
    await JournalEntriesController.instance.saveEntriesToLocalStorage(entry);
    unawaited(Places.instance.stampNew(entry.id!));
    if (overCurrentScreen) {
      openEntry(entry.id!);
    } else {
      selectedEntryId.value = entry.id!;
    }
    Analytics.logEntryCreate(
      page: NewEntryPageType.home,
      buttonClicked: button,
    );
    return entry;
  }

  /// Opens the most recent entry written on today's date in a past year.
  static void openOnThisDay() {
    final matches = onThisDayEntries(journalEntriesList, DateTime.now());
    if (matches.isNotEmpty) selectedEntryId.value = matches.first.id!;
  }
}

/// A photo's own location beats where the phone is now; fall back to the
/// phone only when no photo has one.
Future<void> _placeNewMediaEntry(
  JournalModel entry,
  CapturedMedia media,
) async {
  if (media.kind == Filetype.image) {
    await Places.instance.fillFromPhotos(entry, media.names);
  }
  await Places.instance.stampNew(entry.id!);
}
