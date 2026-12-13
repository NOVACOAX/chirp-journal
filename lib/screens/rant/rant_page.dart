import 'package:chirp_journal/screens/vault/vault_flows.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/journal/journal.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/let_go_log.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/nib_rhymes.dart';
import 'package:chirp_journal/services/quill_json.dart';
import 'package:chirp_journal/services/streak_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/mood/mood_prompt.dart';
import 'package:chirp_journal/widgets/rant/let_go_animation.dart';
import 'package:chirp_journal/widgets/rant/rant_choice_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';

/// A rant: the normal editor, full-screen, on an in-memory draft
/// ([DraftEntries]). Nothing is stored until **Done** → **Keep it** or
/// **Keep it in the vault**. **Let it go** crumples the page, forgets the draft
/// and its media, and logs only the time.
class RantPage extends StatefulWidget {
  const RantPage({super.key, required this.entryId});

  /// The draft's id.
  final String entryId;

  @override
  State<RantPage> createState() => _RantPageState();
}

class _RantPageState extends State<RantPage> {
  /// The rhyme Nib said last, so the next let-go says another.
  static String? _lastRhyme;

  /// Set once the rant is let go: what the crumple shows.
  JournalModel? _gone;
  String? _rhyme;

  /// A sheet, dialog or save is under way, so a second tap or back waits.
  bool _busy = false;

  String get _id => widget.entryId;

  @override
  void initState() {
    super.initState();
    // * Counts as an editor for the whole page, so no streak moment shows
    // * over the crumple after the rant's editor has gone.
    StreakService.instance.editorOpened();
  }

  @override
  void dispose() {
    StreakService.instance.editorClosed();
    super.dispose();
  }

  /// Whether the draft holds anything to lose. The editor keeps the
  /// draft's text current as it changes.
  bool _hasContent(JournalModel draft) => !isBlankEntry(draft);

  void _close() {
    if (mounted) Navigator.of(context).pop();
  }

  /// Nothing written: forget the draft and close. Not a let-go.
  void _closeEmpty() {
    DraftEntries.take(_id);
    _close();
  }

  Future<void> _onDone() async {
    if (_busy || _gone != null) return;
    final draft = DraftEntries.get(_id);
    if (draft == null) return _close();
    if (!_hasContent(draft)) return _closeEmpty();
    _busy = true;
    try {
      while (true) {
        if (!mounted) break;
        final choice = await showRantChoiceSheet(
          context,
          alwaysPrivate: appData.value.alwaysPrivateRants,
        );
        // * No vault yet: set one up first. Backing out of setup shows the
        // * choices again.
        if (choice == RantChoice.keepInVault && !await ensureVaultSetUp()) {
          continue;
        }
        switch (choice) {
          case RantChoice.keep:
            await _keep(vault: false);
          case RantChoice.keepInVault:
            await _keep(vault: true);
          case RantChoice.letGo:
            await _letGo();
          case null:
            break;
        }
        break;
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _onBack() async {
    if (_gone != null) return _close();
    if (_busy) return;
    final draft = DraftEntries.get(_id);
    if (draft == null) return _close();
    if (!_hasContent(draft)) return _closeEmpty();
    _busy = true;
    try {
      final letGo = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Let this rant go?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Keep writing'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Let it go'),
            ),
          ],
        ),
      );
      if (letGo == true) await _letGo();
    } finally {
      _busy = false;
    }
  }

  /// Stores the rant as a normal entry of kind `rant`, then asks for a
  /// mood like any new entry, then closes. In the [vault] it waits, hidden,
  /// and is sealed as the editor closes (or at the next unlock).
  Future<void> _keep({required bool vault}) async {
    final entry = DraftEntries.take(_id);
    if (entry == null) return _close();
    entry.privacyLevel = vault ? 1 : 0;
    // * The media now belongs to a saved entry. Cleared before the save:
    // * a crash between the two leaves a stray file, never a kept rant
    // * with its media deleted by the start-up sweep.
    await DraftEntries.keepMedia(_id);
    NewEntries.mark(_id);
    await JournalEntriesController.instance.saveEntriesToLocalStorage(entry);
    if (!mounted) return;
    await maybeAskForMood(context, _id);
    _close();
  }

  /// Forgets the rant and its media, logs the time, and plays the crumple.
  Future<void> _letGo() async {
    final entry = DraftEntries.take(_id);
    if (entry == null) return _close();
    final rhyme = pickRhyme(last: _lastRhyme);
    _lastRhyme = rhyme;
    // * The editor goes now; it saves nothing once the draft is taken.
    setState(() {
      _gone = entry;
      _rhyme = rhyme;
    });
    // * Only the time is logged, whatever happens to the files: a failed
    // * delete is left for the start-up sweep.
    try {
      await DraftEntries.discardMedia(_id);
    } finally {
      await LetGoLog.instance.record();
    }
  }

  @override
  Widget build(BuildContext context) {
    final gone = _gone;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      // * Journal's Scaffold is transparent, so this supplies the surface.
      child: Material(
        color: Theme.of(context).colorScheme.surface,
        child: gone == null
            ? Journal(key: ValueKey(_id), entryId: _id, onDone: _onDone)
            : SafeArea(
                child: LetGoAnimation(
                  page: _RantPaper(json: gone.json),
                  rhyme: _rhyme,
                  onDone: _close,
                ),
              ),
      ),
    );
  }
}

/// What gets crumpled: the rant's writing on plain paper, without the
/// editor's bars.
class _RantPaper extends StatefulWidget {
  const _RantPaper({required this.json});

  final String? json;

  @override
  State<_RantPaper> createState() => _RantPaperState();
}

class _RantPaperState extends State<_RantPaper> {
  late final QuillController _controller = QuillController(
    document: quillDocumentFromJsonString(widget.json),
    selection: const TextSelection.collapsed(offset: 0),
    readOnly: true,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: QuillEditor.basic(
        controller: _controller,
        config: const QuillEditorConfig(
          scrollable: false,
          expands: false,
          showCursor: false,
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        ),
      ),
    );
  }
}
