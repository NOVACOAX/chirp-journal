import 'dart:async';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/nib/nib_chat_page.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/services/places.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// The kinds of writing the ✏️ button and the app shortcuts can start.
enum NewEntryKind { entry, rant, tea, nib }

/// The ✏️ button's sheet: Entry, Rant or Tea. Null when dismissed.
Future<NewEntryKind?> showNewEntrySheet(BuildContext context) {
  return showModalBottomSheet<NewEntryKind>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      Widget row(IconData icon, String label, NewEntryKind kind) => ListTile(
        leading: Icon(icon),
        title: Text(label),
        onTap: () => Navigator.of(context).pop(kind),
      );
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            row(Icons.edit_outlined, 'Entry', NewEntryKind.entry),
            row(
              Icons.local_fire_department_outlined,
              'Rant',
              NewEntryKind.rant,
            ),
            row(Icons.emoji_food_beverage_outlined, 'Tea', NewEntryKind.tea),
            row(Icons.chat_bubble_outline, 'Talk to Nib', NewEntryKind.nib),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

/// Starts a new [kind] of writing and opens it.
///
/// - Entry: a new entry, opened like the ✏️ button always has.
/// - Rant: an in-memory draft, opened full-screen at `/rant`. Nothing is
///   stored, synced or logged to analytics unless the writer keeps it.
/// - Tea: a new private tea entry ([createTeaEntry]).
/// - Nib: the chat with Nib ([openNibChat]); nothing is made unless the
///   writer saves the summary.
Future<void> startEntry(
  NewEntryKind kind, {
  NewEntryPageType? page,
  NewEntryButtonType button = NewEntryButtonType.floatingActionButton,
}) async {
  switch (kind) {
    case NewEntryKind.entry:
      await _createEntry(_newEntry(), page: page, button: button);
    case NewEntryKind.rant:
      final rant = _newEntry(kind: 'rant');
      DraftEntries.start(rant);
      unawaited(Places.instance.stampNew(rant.id!));
      await Get.toNamed(RouteClass.rant, arguments: rant.id);
    case NewEntryKind.tea:
      await createTeaEntry(page: page, button: button);
    case NewEntryKind.nib:
      final context = Get.context;
      if (context != null) await openNibChat(context);
  }
}

/// Creates a tea entry and opens it. It starts private, so neither early
/// saves nor sync show it before the writer has chosen.
Future<void> createTeaEntry({
  NewEntryPageType? page,
  NewEntryButtonType button = NewEntryButtonType.floatingActionButton,
}) => _createEntry(
  _newEntry(kind: 'tea', privacyLevel: 1),
  page: page,
  button: button,
);

JournalModel _newEntry({String? kind, int privacyLevel = 0}) {
  final now = DateTime.now();
  return JournalModel(
    id: now.microsecondsSinceEpoch.toString(),
    timestamp: now,
    kind: kind,
    privacyLevel: privacyLevel,
  );
}

/// Saves [entry] as new and opens it, as the ✏️ button always has.
Future<void> _createEntry(
  JournalModel entry, {
  NewEntryPageType? page,
  required NewEntryButtonType button,
}) async {
  NewEntries.mark(entry.id!);
  await JournalEntriesController.instance.saveEntriesToLocalStorage(entry);
  unawaited(Places.instance.stampNew(entry.id!));
  selectedEntryId.value = entry.id!;
  Analytics.logEntryCreate(
    page: page ?? NewEntryPageType.home,
    buttonClicked: button,
  );
}
