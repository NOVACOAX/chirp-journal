import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/mood/mood_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

/// Tea (gossip) entries: dated updates, the people in an entry, and the
/// question asked as a new tea entry is closed.

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _updatePrefix = 'Update · ';

String _two(int n) => n.toString().padLeft(2, '0');

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// "Update · 12 Dec 2026", or "Update · 12 Dec 2026, 14:05" when
/// [lastUpdate] was the same day, so two updates that day can be told apart.
String teaUpdateHeading(DateTime now, {DateTime? lastUpdate}) {
  final date = '${now.day} ${_months[now.month - 1]} ${now.year}';
  final withTime = lastUpdate != null && _sameDay(lastUpdate, now);
  return withTime
      ? '$_updatePrefix$date, ${_two(now.hour)}:${_two(now.minute)}'
      : '$_updatePrefix$date';
}

/// Adds an update heading (header 3, [teaUpdateHeading]) on a new line at
/// the end of [c]'s document, then a blank line with the cursor on it.
void addTeaUpdate(
  QuillController c, {
  required DateTime now,
  DateTime? lastUpdate,
}) {
  final heading = teaUpdateHeading(now, lastUpdate: lastUpdate);
  final doc = c.document;
  // * The document always ends in a newline; insert just before it. An
  // * empty last line takes the heading itself.
  final end = doc.length - 1;
  final text = doc.toPlainText();
  final lastLineEmpty = end == 0 || text[end - 1] == '\n';
  final start = lastLineEmpty ? end : end + 1;
  c.replaceText(end, 0, '${lastLineEmpty ? '' : '\n'}$heading\n', null);
  final blank = start + heading.length + 1;
  // * The new lines may have taken a list or quote from the line above.
  for (final attr in [
    Attribute.clone(Attribute.list, null),
    Attribute.clone(Attribute.blockQuote, null),
    Attribute.clone(Attribute.codeBlock, null),
    Attribute.clone(Attribute.indent, null),
  ]) {
    c.formatText(start, blank - start, attr);
  }
  c.formatText(start, heading.length, Attribute.h3);
  c.formatText(blank, 0, Attribute.clone(Attribute.header, null));
  c.updateSelection(TextSelection.collapsed(offset: blank), ChangeSource.local);
}

final _headingPattern = RegExp(
  r'^Update · (\d{1,2}) ([A-Z][a-z]{2}) (\d{4})(?:, (\d{2}):(\d{2}))?$',
);

/// When the last update heading in [d] was written: that day at midnight
/// when the heading has no time. Null when there is none.
DateTime? lastTeaUpdate(Document d) {
  DateTime? last;
  for (final node in d.root.children) {
    if (node is! Line) continue;
    if (node.style.attributes[Attribute.header.key]?.value != 3) continue;
    final match = _headingPattern.firstMatch(
      node.toPlainText().replaceAll('\n', ''),
    );
    if (match == null) continue;
    final month = _months.indexOf(match.group(2)!) + 1;
    if (month == 0) continue;
    last = DateTime(
      int.parse(match.group(3)!),
      month,
      int.parse(match.group(1)!),
      int.parse(match.group(4) ?? '0'),
      int.parse(match.group(5) ?? '0'),
    );
  }
  return last;
}

/// [people] with [name] added at the end, trimmed. Blank names and names
/// already there (any case) leave the list as it was.
List<String> addPerson(List<String> people, String name) {
  final trimmed = name.trim();
  if (trimmed.isEmpty) return List.of(people);
  final lower = trimmed.toLowerCase();
  if (people.any((p) => p.toLowerCase() == lower)) return List.of(people);
  return [...people, trimmed];
}

/// Every name used in an entry's people, once each (any case; the first
/// spelling wins), in alphabetical order. Deleted entries don't count.
Iterable<String> knownPeople(Iterable<JournalModel> entries) {
  final names = <String, String>{};
  for (final entry in entries) {
    if (entry.isDeleted) continue;
    for (final name in entry.people) {
      final trimmed = name.trim();
      if (trimmed.isEmpty) continue;
      names.putIfAbsent(trimmed.toLowerCase(), () => trimmed);
    }
  }
  final sorted = names.values.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  return sorted;
}

/// Tea entries already asked about this session (kept, kept private or
/// dismissed), so leaving one again doesn't ask twice.
final Set<String> _answered = {};

@visibleForTesting
void resetTeaAnswers() => _answered.clear();

/// Records that [id] has been asked about.
void markTeaAnswered(String id) => _answered.add(id);

/// Whether closing [entry] should ask **Keep it** / **Keep it private**:
/// a tea entry made this session, still private, with something in it,
/// not asked yet, and "Always keep tea private" off.
bool shouldAskToKeepTea(JournalModel entry, {required bool alwaysPrivate}) {
  final id = entry.id;
  if (alwaysPrivate || id == null || !entry.isTea) return false;
  if (!entry.isPrivate || entry.isDeleted) return false;
  if (!NewEntries.isCreated(id) || _answered.contains(id)) return false;
  return !isBlankEntry(entry);
}

/// What to do with a new tea entry.
enum TeaChoice { keep, keepPrivate }

/// Asks whether a new tea entry shows on Home or stays private. Null when
/// dismissed, which leaves it private.
Future<TeaChoice?> showTeaKeepSheet(BuildContext context) {
  return showModalBottomSheet<TeaChoice>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      Widget row(IconData icon, String label, TeaChoice choice) => ListTile(
        leading: Icon(icon),
        title: Text(label),
        onTap: () => Navigator.of(context).pop(choice),
      );
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row(Icons.check, 'Keep it', TeaChoice.keep),
            row(Icons.lock_outline, 'Keep it private', TeaChoice.keepPrivate),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

/// **Keep it**: [entry] is no longer private and shows on Home.
Future<void> keepTea(JournalModel entry) async {
  if (entry.id != null) markTeaAnswered(entry.id!);
  entry.privacyLevel = 0;
  await JournalEntriesController.instance.saveEntriesToLocalStorage(entry);
}

/// Asks about tea entry [entryId] when [shouldAskToKeepTea] says so.
Future<void> maybeAskToKeepTea(BuildContext context, String entryId) async {
  final entry = findEntry(entryId);
  if (entry == null ||
      !shouldAskToKeepTea(
        entry,
        alwaysPrivate: appData.value.alwaysPrivateTea,
      )) {
    return;
  }
  markTeaAnswered(entryId);
  final choice = await showTeaKeepSheet(context);
  if (choice == TeaChoice.keep) await keepTea(entry);
}

/// Called as the user leaves entry [entryId] on a phone: a new tea entry
/// asks whether to keep it private, then the usual mood prompt.
Future<void> askOnLeavingNewEntry(BuildContext context, String entryId) async {
  if (entryId.isEmpty) return;
  await maybeAskToKeepTea(context, entryId);
  if (!context.mounted) {
    NewEntries.clear(entryId);
    return;
  }
  await maybeAskForMood(context, entryId);
}
