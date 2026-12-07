import 'package:chirp_journal/config/quick_actions.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/entry_media.dart';
import 'package:chirp_journal/services/notification_planner.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

/// Actions started from outside the app's own screens: notification taps
/// and home-screen quick actions.
///
/// On a cold start these arrive before the journal is open, so the last one
/// is held until [journalReady] is called.
class AppActions {
  AppActions._();

  static String? _pending;

  static void handle(String action) {
    if (kDebugMode) {
      print('AppActions.handle($action)');
    }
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
    await JournalEntriesController.instance.saveEntriesToLocalStorage(entry);
    selectedEntryId.value = entry.id!;
    Analytics.logEntryCreate(
      page: NewEntryPageType.home,
      buttonClicked: NewEntryButtonType.quickAction,
    );
  }

  /// Creates an empty entry and opens it, like the + button does.
  static Future<JournalModel> newEntry({
    required NewEntryButtonType button,
  }) async {
    final entry = JournalModel(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      timestamp: DateTime.now(),
    );
    await JournalEntriesController.instance.saveEntriesToLocalStorage(entry);
    selectedEntryId.value = entry.id!;
    Analytics.logEntryCreate(
      page: NewEntryPageType.home,
      buttonClicked: button,
    );
    return entry;
  }

  /// Opens the most recent entry written on today's date in a past year.
  static void openOnThisDay() {
    final now = DateTime.now();
    final match = journalEntriesList.firstWhereOrNull((entry) {
      final t = entry.timestamp;
      return t != null &&
          t.month == now.month &&
          t.day == now.day &&
          t.year < now.year &&
          entry.privacyLevel == 0;
    });
    if (match?.id != null) selectedEntryId.value = match!.id!;
  }
}
