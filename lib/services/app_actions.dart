import 'dart:async';
import 'dart:io';

import 'package:chirp_journal/services/entry_lookup.dart';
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
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/screens/journal/journal_page.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:chirp_journal/services/share_intake.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/widgets/clips/add_clip_sheet.dart';
import 'package:chirp_journal/widgets/new_entry_sheet.dart';
import 'package:chirp_journal/services/places.dart';
import 'package:chirp_journal/services/routes.dart';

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

  /// Opens an entry over the current screen; replaced in tests.
  @visibleForTesting
  static Future<void> Function(String id) open = openEntry;

  /// Tells the writer how many shared items couldn't be added.
  @visibleForTesting
  static void Function(int skipped) onShareSkipped = _shareSkippedNote;

  /// Waits for the home screen to build before a share opens its entry.
  @visibleForTesting
  static Future<void> Function() beforeShare = _nextFrame;

  static SharedPayload? _pendingShare;
  static Future<void>? _shareRun;

  /// Completes once the last share handed over has been made into an
  /// entry (or dropped).
  @visibleForTesting
  static Future<void> get shareDone => _shareRun ?? Future<void>.value();

  @visibleForTesting
  static void resetShareForTest() {
    _pendingShare = null;
    _shareRun = null;
    open = openEntry;
    onShareSkipped = _shareSkippedNote;
    beforeShare = _nextFrame;
  }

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
  static void journalReady() {
    _flush();
    _flushShare();
  }

  /// Text or media another app shared: becomes one new entry that opens.
  /// Held until the journal is open (cold start, or signed out); a newer
  /// share replaces one still waiting.
  static void handleShare(SharedPayload payload) {
    if (payload.isEmpty) return;
    _pendingShare = payload;
    _flushShare();
  }

  static void _flushShare() {
    final payload = _pendingShare;
    if (payload == null || !Get.isRegistered<JournalEntriesController>()) {
      return;
    }
    // * Taken before any await, so a second journalReady can't run it again.
    _pendingShare = null;
    final previous = _shareRun ?? Future<void>.value();
    _shareRun = previous.then((_) => _runShare(payload));
  }

  static Future<void> _runShare(SharedPayload payload) async {
    try {
      await beforeShare();
      final entry = JournalModel(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        timestamp: DateTime.now(),
      );
      var skipped = payload.failed;
      final byKind = <FileSelectType, List<File>>{};
      for (final f in payload.files) {
        final kind = selectTypeForMime(f.mime);
        if (kind == null) {
          skipped++;
        } else {
          (byKind[kind] ??= []).add(File(f.path));
        }
      }
      final images = <String>[];
      for (final MapEntry(key: kind, value: files) in byKind.entries) {
        final media = await savePickedFiles(files, kind);
        skipped += files.length - media.names.length;
        attachMedia(entry, media);
        if (media.kind == Filetype.image) images.addAll(media.names);
      }
      final body = sharedBodyText(payload.text, payload.subject);
      if (body != null) entry.json = sharedDeltaJson(body);
      final hasMedia =
          (entry.images?.isNotEmpty ?? false) ||
          (entry.videos?.isNotEmpty ?? false) ||
          (entry.audio?.isNotEmpty ?? false);
      if (body == null && !hasMedia) {
        if (skipped > 0) onShareSkipped(skipped);
        return;
      }
      NewEntries.mark(entry.id!);
      await JournalEntriesController.instance.saveEntriesToLocalStorage(entry);
      unawaited(
        _placeNewMediaEntry(entry, CapturedMedia(Filetype.image, images)),
      );
      Analytics.logEntryCreate(
        page: NewEntryPageType.home,
        buttonClicked: NewEntryButtonType.share,
      );
      if (skipped > 0) onShareSkipped(skipped);
      await open(entry.id!);
    } catch (e) {
      if (kDebugMode) print('Share failed: $e');
    }
  }

  static Future<void> _nextFrame() async {
    WidgetsBinding.instance.ensureVisualUpdate();
    await WidgetsBinding.instance.endOfFrame;
  }

  static void _shareSkippedNote(int skipped) {
    if (kDebugMode) print('Share: $skipped item(s) could not be added');
    // * Get's overlay snackbar: shows over whatever screen is up, like the
    // * app's other notes.
    DialogHelper.errorSnackBar(
      title: "Couldn't add everything",
      body: skipped == 1
          ? "Couldn't add 1 of the shared files."
          : "Couldn't add $skipped of the shared files.",
    );
  }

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
    final shinyId = shinyEntryIdFromPayload(action);
    if (shinyId != null) {
      if (findEntry(shinyId) != null) await openEntry(shinyId);
      return;
    }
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
      case openStreaks:
        if (Get.currentRoute != RouteClass.streaks) {
          await Get.toNamed(RouteClass.streaks);
        }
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
