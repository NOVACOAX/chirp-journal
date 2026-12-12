import 'dart:io';
import 'dart:math';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/clips.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/streak_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';

/// Settings › One second a day: how long each day's clip is, 1 to 5
/// whole seconds. A per-phone setting (GetStorage), not synced.
abstract final class ClipSettings {
  static const _key = 'clipSeconds';
  static Map<String, Object?>? _memory;

  /// Keeps the setting in memory instead of GetStorage, for tests.
  @visibleForTesting
  static void useMemoryStore() => _memory = {};

  static int get clipSeconds {
    final v = _memory != null ? _memory![_key] : GetStorage().read(_key);
    return v is int ? v.clamp(1, 5) : 1;
  }

  static set clipSeconds(int seconds) {
    final v = seconds.clamp(1, 5);
    if (_memory != null) {
      _memory![_key] = v;
    } else {
      GetStorage().write(_key, v);
    }
  }
}

/// Saves and deletes One second a day clips. A clip is a journal entry
/// (`kind: 'clip'`), so sync, backup and media cleanup treat it like any
/// other entry.
class ClipService {
  ClipService._();
  static final ClipService instance = ClipService._();

  @visibleForTesting
  DateTime Function() clock = DateTime.now;

  final _rng = Random();

  /// Run after a clip is saved or deleted (notifications, the widget).
  final List<VoidCallback> _listeners = [];
  void addListener(VoidCallback listener) => _listeners.add(listener);

  /// Moves the trimmed clip at [trimmedPath] into the media folder and
  /// saves it as [day]'s clip, replacing any clip that day already had
  /// (both phones' clips, when two phones each saved one).
  Future<JournalModel> saveClip(DateTime day, String trimmedPath) async {
    final now = clock();
    final name = clipFileName(day, _rng);
    final dir = Directory('${appData.value.directory}/media/videos');
    await dir.create(recursive: true);
    await _move(File(trimmedPath), '${dir.path}/$name');

    final controller = JournalEntriesController.instance;
    for (final old in clipsOnDay(allJournalEntries, day)) {
      await controller.deleteEntry(id: old.id!);
    }
    final isToday =
        day.year == now.year && day.month == now.month && day.day == now.day;
    final entry = JournalModel(
      id: now.microsecondsSinceEpoch.toString(),
      timestamp: isToday
          ? now
          : DateTime(day.year, day.month, day.day, now.hour, now.minute),
      videos: [name],
      kind: clipKind,
    );
    // * Made here, so streak moments may celebrate it; never asks for a mood.
    NewEntries.markCreated(entry.id!);
    await controller.saveEntriesToLocalStorage(entry);
    _changed();
    return entry;
  }

  /// Deletes every clip of [day].
  Future<void> deleteClip(DateTime day) async {
    final controller = JournalEntriesController.instance;
    for (final old in clipsOnDay(allJournalEntries, day)) {
      await controller.deleteEntry(id: old.id!);
    }
    _changed();
  }

  void _changed() {
    StreakService.instance.check(celebrate: true);
    for (final l in List.of(_listeners)) {
      l();
    }
  }

  static Future<void> _move(File from, String to) async {
    try {
      await from.rename(to);
    } on FileSystemException {
      await from.copy(to);
      await from.delete();
    }
  }
}
