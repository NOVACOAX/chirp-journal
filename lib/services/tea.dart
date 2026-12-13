import 'package:chirp_journal/screens/vault/vault_flows.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/tea_headings.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/mood/mood_prompt.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

export 'tea_headings.dart' show teaUpdateHeading;

/// Tea (gossip) entries: dated updates, the people in an entry, and the
/// question asked as a new tea entry is closed.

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

/// When the last update heading in [d] was written: that day at midnight
/// when the heading has no time. Null when there is none.
DateTime? lastTeaUpdate(Document d) {
  DateTime? last;
  for (final node in d.root.children) {
    if (node is! Line) continue;
    if (node.style.attributes[Attribute.header.key]?.value != 3) continue;
    final at = parseTeaUpdateHeading(node.toPlainText().replaceAll('\n', ''));
    if (at != null) last = at;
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

/// Tea entries already asked about this session (kept, kept in the vault
/// or dismissed), so leaving one again doesn't ask twice.
final Set<String> _answered = {};

@visibleForTesting
void resetTeaAnswers() => _answered.clear();

/// Records that [id] has been asked about.
void markTeaAnswered(String id) => _answered.add(id);

/// Whether closing [entry] should ask **Keep it** / **Keep it in the
/// vault**: a tea entry made this session, still waiting for the vault,
/// with something in it, not asked yet, and "Always put tea in the vault"
/// off.
bool shouldAskToKeepTea(JournalModel entry, {required bool alwaysPrivate}) {
  final id = entry.id;
  if (alwaysPrivate || id == null || !entry.isTea) return false;
  if (!entry.isPrivate || entry.isDeleted) return false;
  if (!NewEntries.isCreated(id) || _answered.contains(id)) return false;
  return !isBlankEntry(entry);
}

/// What to do with a new tea entry.
enum TeaChoice { keep, keepInVault }

/// Asks whether a new tea entry shows on Home or goes in the vault. Null
/// when dismissed, which means the vault.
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
            row(
              Icons.lock_outline,
              'Keep it in the vault',
              TeaChoice.keepInVault,
            ),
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

/// **Keep it in the vault**: [entry] stays waiting and is sealed once no
/// editor shows it. With no vault yet, setup comes first; backing out of
/// it keeps the tea in the journal, so nothing is hidden without a vault.
Future<void> keepTeaInVault(JournalModel entry) async {
  if (entry.id != null) markTeaAnswered(entry.id!);
  if (await ensureVaultSetUp()) return;
  await keepTea(entry);
  DialogHelper.infoSnackBar(body: 'Kept in your journal');
}

/// Asks about new tea entry [entryId]: Keep it, or the vault (also when
/// dismissed). With "Always put tea in the vault" on, the vault without
/// asking.
Future<void> maybeAskToKeepTea(BuildContext context, String entryId) async {
  final entry = findEntry(entryId);
  if (entry == null || !shouldAskToKeepTea(entry, alwaysPrivate: false)) {
    return;
  }
  markTeaAnswered(entryId);
  final vault = VaultService.instance;
  // * Not sealed while the writer decides.
  vault.hold(entryId);
  try {
    final choice = appData.value.alwaysPrivateTea
        ? TeaChoice.keepInVault
        : await showTeaKeepSheet(context);
    if (choice == TeaChoice.keep) {
      await keepTea(entry);
    } else {
      await keepTeaInVault(entry);
    }
  } finally {
    vault.release(entryId);
  }
}

/// Called as the user leaves entry [entryId] on a phone: a new tea entry
/// asks whether to keep it in the vault, then the usual mood prompt.
Future<void> askOnLeavingNewEntry(BuildContext context, String entryId) async {
  if (entryId.isEmpty) return;
  await maybeAskToKeepTea(context, entryId);
  if (!context.mounted) {
    NewEntries.clear(entryId);
    return;
  }
  await maybeAskForMood(context, entryId);
}
