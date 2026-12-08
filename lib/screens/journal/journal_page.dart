import 'package:chirp_journal/screens/journal/journal.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/mood/mood_prompt.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Opens entry [id] in the editor on top of the current screen; back returns
/// to it. Use from screens outside the wrapper's detail pane (e.g. analytics).
Future<void> openEntry(String id) async {
  if (selectedEntryId.value == id) {
    // * Two-pane: the wrapper's pane would stay mounted under the route with
    // * this entry's text loaded once, and on closing later save that stale
    // * text over the route's edits. Closing it first makes it save now;
    // * waiting a frame lets it dispose before the route's editor reads
    // * the entry.
    // * Closing it must not throw away a new entry that is still empty.
    NewEntries.reopening(id);
    selectedEntryId.value = '';
    await WidgetsBinding.instance.endOfFrame;
  }
  await Get.toNamed(RouteClass.journal, arguments: {'entryId': id});
}

/// Standalone host for [Journal], reading `Get.arguments['entryId']`.
///
/// Mirrors the wrapper's single-pane back: asks for a mood on a new entry
/// before closing. One [PopScope] handles every back, including [Journal]'s
/// own back arrow and its delete action (both call `maybePop`).
class JournalPage extends StatefulWidget {
  const JournalPage({super.key});

  @override
  State<JournalPage> createState() => _JournalPageState();
}

class _JournalPageState extends State<JournalPage> {
  late final String _id = Get.arguments?['entryId'] ?? '';

  /// True while the mood prompt is up, so a second back neither asks again
  /// nor pops twice.
  bool _closing = false;

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    try {
      await maybeAskForMood(context, _id);
    } finally {
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      // * Journal's Scaffold is transparent (the wrapper's pane sits behind
      // * it), so this host supplies the surface.
      child: Material(
        color: Get.theme.colorScheme.surface,
        child: Journal(key: ValueKey(_id), entryId: _id, isTwoPane: false),
      ),
    );
  }
}
