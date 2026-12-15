import 'dart:math';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';

bool _gratitudePrompt(String id) =>
    promptById(id)?.topic == PromptTopic.gratitude;

/// A good past moment for a "shiny moment" reminder: 30+ days old, a Good
/// or Great mood or written from a gratitude prompt, not in the vault or
/// waiting for it, not deleted, not a clip, and not in [recentlyUsed].
JournalModel? pickShinyMoment(
  Iterable<JournalModel> entries,
  DateTime now,
  Random r, {
  Set<String> recentlyUsed = const {},
  bool Function(String promptId)? isGratitudePrompt,
}) {
  final gratitude = isGratitudePrompt ?? _gratitudePrompt;
  final cutoff = now.subtract(const Duration(days: 30));
  final candidates = [
    for (final e in entries)
      if (e.id != null &&
          e.timestamp != null &&
          !e.timestamp!.isAfter(cutoff) &&
          !e.isPrivate &&
          !e.isDeleted &&
          !e.isClip &&
          !recentlyUsed.contains(e.id) &&
          ((e.mood ?? 0) >= 4 ||
              (e.promptId != null && gratitude(e.promptId!))))
        e,
  ];
  if (candidates.isEmpty) return null;
  return candidates[r.nextInt(candidates.length)];
}

/// Which entry each planned shiny moment showed (day → entry id), so an
/// entry isn't picked again within 90 days. Kept on this phone.
abstract final class ShinyLog {
  static const _key = 'shinyMoments';
  static Map<String, Object?>? _memory;

  @visibleForTesting
  static void useMemoryStore() => _memory = {};

  static String dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static Map<String, String> _read() {
    final raw = _memory != null ? _memory![_key] : GetStorage().read(_key);
    return raw is Map ? Map<String, String>.from(raw) : {};
  }

  static void _write(Map<String, String> v) {
    if (_memory != null) {
      _memory![_key] = v;
    } else {
      GetStorage().write(_key, v);
    }
  }

  /// Entries used on other days in the 90 days around [day].
  static Set<String> usedAround(DateTime day) {
    final from = day.subtract(const Duration(days: 90));
    final mine = dayKey(day);
    return {
      for (final e in _read().entries)
        if (e.key != mine && e.key.compareTo(dayKey(from)) >= 0) e.value,
    };
  }

  static void record(DateTime day, String entryId) {
    final from = dayKey(day.subtract(const Duration(days: 120)));
    final all = _read()..removeWhere((k, _) => k.compareTo(from) < 0);
    all[dayKey(day)] = entryId;
    _write(all);
  }
}

/// The shiny moment for [day], the same one each time the plan is made.
({String entryId, DateTime date})? shinyMomentFor(
  DateTime day,
  Iterable<JournalModel> entries,
) {
  final pick = pickShinyMoment(
    entries,
    day,
    Random(day.year * 10000 + day.month * 100 + day.day),
    recentlyUsed: ShinyLog.usedAround(day),
  );
  if (pick == null) return null;
  ShinyLog.record(day, pick.id!);
  return (entryId: pick.id!, date: pick.timestamp!);
}
