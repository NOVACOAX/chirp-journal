import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:get/get.dart';
import 'package:flutter_keyboard_visibility/flutter_keyboard_visibility.dart';
import 'package:chirp_journal/widgets/nib/nib_entry_header.dart';
import 'package:chirp_journal/screens/vault/vault_flows.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/widgets/vault/vault_lock_icon.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/quill_json.dart';
import 'package:chirp_journal/screens/journal/media_carousel.dart';
import 'package:chirp_journal/screens/journal/journal_floating_action_button.dart';
import 'package:chirp_journal/screens/journal/journal_text_edit_toolbar.dart';
import 'package:chirp_journal/widgets/dictation/dictation_bar.dart';
import 'package:chirp_journal/screens/other/feedback.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/streak_service.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/home_rows.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:path/path.dart' as path;
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/widgets/favorite_icon_button.dart';
import 'package:chirp_journal/widgets/mood/mood_face.dart';
import 'package:chirp_journal/widgets/mood/mood_inline_card.dart';
import 'package:chirp_journal/widgets/mood/mood_prompt.dart';
import 'package:chirp_journal/widgets/mood/mood_sheet.dart';
import 'package:share_plus/share_plus.dart';
import 'package:chirp_journal/widgets/pdf/pdf_options_sheet.dart';
import 'package:chirp_journal/widgets/place_sheet.dart';
import 'package:chirp_journal/services/backgrounds.dart';
import 'package:chirp_journal/widgets/backgrounds/mood_background.dart';
import 'package:chirp_journal/widgets/prompts/prompt_suggestion.dart';
import 'package:chirp_journal/widgets/prompts/prompt_header.dart';
import 'package:chirp_journal/services/prompts.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:chirp_journal/services/tea.dart';
import 'package:chirp_journal/widgets/people_chips.dart';
import 'package:chirp_journal/screens/map/entry_place_map.dart';
import 'package:chirp_journal/services/places.dart';

class Journal extends StatefulWidget {
  final String entryId;
  final bool isTwoPane;

  /// Null when hosted outside the wrapper (see `JournalPage`): a label tap
  /// then does nothing, as there is no search to open.
  final SearchController? searchController;

  /// Shows **Done** in the top bar and calls this when it's tapped, after
  /// saving the text. The rant page uses it to offer keep or let go.
  final VoidCallback? onDone;

  const Journal({
    super.key,
    required this.entryId,
    this.searchController,
    this.isTwoPane = false,
    this.onDone,
  });

  @override
  State<Journal> createState() => _JournalState();
}

class _JournalState extends State<Journal> with WidgetsBindingObserver {
  late QuillController _controller;

  /// The toolbar mic. Stops when the editor closes.
  late final DictationSession _dictation = DictationSession(
    controller: _controller,
  );
  final TextEditingController labelController = TextEditingController();
  final RxList<MapEntry<MediaType, String>> selectedMedia =
      <MapEntry<MediaType, String>>[].obs;
  // final String entryId = Get.arguments?['entryId'] ?? '';
  var entry = Rx<JournalModel?>(null);
  bool isEmpty = true;
  late RxInt mediaCount;
  final FocusNode _quillFocusNode = FocusNode();
  var keyboardVisibilityController = KeyboardVisibilityController();
  RxBool showTextFormat = false.obs;

  /// Whether the editor holds any text. Tracked so the entry is saved the
  /// moment that changes: the mood prompt reads the saved text, and new
  /// entries otherwise only save when the editor closes.
  bool _hasText = false;

  /// Document length when [_hasText] was last worked out. Text can only
  /// appear or vanish when the length changes, so other notifications
  /// (selection, formatting) skip the plain-text pass.
  int _lastLength = 0;

  /// Two-pane only: the new-entry mood card is up. It stays up while the
  /// user picks, until closed, rather than vanishing at the first tap.
  /// The state is per entry: the wrapper keys [Journal] by entry id.
  bool _moodCardOpen = false;

  /// Opened on an unsaved draft (a rant). Its page decides what becomes of
  /// it, so the editor never throws it away, and once the page has taken
  /// it (kept or let go) the editor saves nothing more. Set once: a kept
  /// rant stays open under the mood sheet before the page closes.
  bool _draft = false;

  bool get _draftTaken => _draft && !DraftEntries.isDraft(widget.entryId);

  /// Tells the vault this editor is open: locking saves and closes it if
  /// it shows a vault entry, and a waiting entry isn't sealed under it.
  VaultEditor? _vaultEditor;

  /// Closes this editor: the wrapper's pane, or the route it sits in,
  /// with any sheet, dialog or screen opened over it. Never asks for a
  /// mood on the way.
  void _closeEditor() {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) {
      navigator.popUntil((r) => r == route);
    }
    if (selectedEntryId.value == widget.entryId) {
      selectedEntryId.value = '';
    } else if (route != null && !route.isFirst) {
      navigator.pop();
    }
  }

  /// Blank-page prompts, in shuffle order, built the first time one shows.
  List<Prompt>? _shuffle;
  int _shuffleIndex = 0;

  /// A prompt is suggested on a blank entry made this session (picking a
  /// mood first doesn't count as writing), unless that day already has
  /// another entry.
  bool _showSuggestion() {
    final current = entry.value;
    if (current?.id == null || current!.promptId != null) return false;
    if (!NewEntries.isCreated(current.id!)) return false;
    if (_hasText || mediaCount.value > 0) return false;
    return !_dayHasOtherEntry(current);
  }

  bool _dayHasOtherEntry(JournalModel current) {
    final day = current.timestamp ?? DateTime.now();
    for (final e in journalEntriesList) {
      final at = e.timestamp;
      if (e.id == current.id || e.isDeleted || at == null) continue;
      if (at.year == day.year && at.month == day.month && at.day == day.day) {
        return true;
      }
    }
    return false;
  }

  Future<void> _editPlace() async {
    final current = entry.value;
    if (current == null) return;
    await showPlaceSheet(current);
    if (mounted) setState(() {});
  }

  /// A new entry left with nothing in it (a prompt alone doesn't count) is
  /// thrown away as the editor closes. Not while it is still selected (the
  /// pane rebuilt for a layout change) or being moved into a route.
  void _discardIfBlank() {
    if (_draft) return;
    final current = entry.value;
    final id = current?.id;
    if (id == null || current!.isDeleted) return;
    if (NewEntries.takeReopening(id)) return;
    if (!NewEntries.isCreated(id) || selectedEntryId.value == id) return;
    if (!isBlankEntry(current)) return;
    JournalEntriesController.instance.deleteEntry(id: id);
  }

  Prompt _suggested() {
    _shuffle ??= () {
      final now = DateTime.now();
      final lean = moodLean(journalEntriesList, now);
      final first = promptForDay(now, lean: lean, entries: journalEntriesList);
      return shuffleOrder(first, lean);
    }();
    return _shuffle![_shuffleIndex % _shuffle!.length];
  }

  Future<void> _setPrompt(String? id) async {
    final current = entry.value;
    if (current == null) return;
    current.promptId = id;
    await JournalEntriesController.instance.saveEntriesToLocalStorage(current);
    if (mounted) setState(() {});
  }

  Future<void> _removePrompt() async {
    final removed = entry.value?.promptId;
    if (removed == null) return;
    await _setPrompt(null);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Prompt removed'),
        action: SnackBarAction(
          label: 'Undo',
          onPressed: () => _setPrompt(removed),
        ),
      ),
    );
  }

  List<Widget> _promptArea() => [
    if (entry.value?.isNib ?? false) const NibEntryHeader(),
    ..._promptOnly(),
  ];

  List<Widget> _promptOnly() {
    if (_draft) return const [];
    final prompt = promptById(entry.value?.promptId);
    if (prompt != null) {
      return [PromptHeader(prompt: prompt, onRemove: _removePrompt)];
    }
    if (!_showSuggestion()) return const [];
    final suggested = _suggested();
    return [
      PromptSuggestion(
        prompt: suggested,
        onShuffle: () => setState(() => _shuffleIndex++),
        onUse: () => _setPrompt(suggested.id),
      ),
    ];
  }

  /// Saves a moment after typing stops. Before this the editor saved new
  /// entries only when it closed, so a phone that killed the app in the
  /// background lost everything written since it opened.
  static const _saveDelay = Duration(seconds: 1);
  Timer? _saveTimer;
  StreamSubscription<DocChange>? _docChanges;

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(_saveDelay, saveJournal);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // * Leaving the app: the phone may kill it without closing the editor.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _saveTimer?.cancel();
      saveJournal();
    }
  }

  void _onTextChanged() {
    final length = _controller.document.length;
    if (length == _lastLength) return;
    _lastLength = length;
    final has = _controller.document.toPlainText().trim().isNotEmpty;
    if (has == _hasText) return;
    _hasText = has;
    saveJournal();
    _maybeOpenMoodCard();
    if (mounted) setState(() {});
  }

  /// A draft's text is kept current in memory on every document change
  /// (not on cursor moves), so its page can tell at any back press whether
  /// there is anything to lose, and keeps the latest text. Memory only:
  /// nothing is stored.
  String? _draftJson;
  StreamSubscription<DocChange>? _draftChanges;

  void _keepDraftText() {
    if (!_draft) return;
    final draft = DraftEntries.get(widget.entryId);
    if (draft == null) return;
    final json = jsonEncode(_controller.document.toDelta().toJson());
    if (json == _draftJson) return;
    _draftJson = json;
    draft.json = json;
    entry.value?.json = json;
  }

  Future<void> _openMoodSheet() async {
    final current = entry.value;
    if (current == null || current.isDeleted) return;
    // * Opening it by hand counts as the prompt having been shown.
    NewEntries.clear(current.id!);
    await showMoodSheet(context, current);
    if (mounted) setState(() {});
  }

  /// Two-pane only: leaving an entry doesn't pop there, so the new-entry
  /// prompt is a card at the bottom of the editor instead. Opened once the
  /// entry has something in it; called on load and when text appears.
  void _maybeOpenMoodCard() {
    final current = entry.value;
    if (_moodCardOpen || !widget.isTwoPane || current?.id == null) return;
    _moodCardOpen = shouldAskForMood(
      current!,
      settingOn: appData.value.askMoodOnNewEntry,
      isNew: NewEntries.isNew(current.id!),
    );
  }

  bool _showMoodCard() =>
      widget.isTwoPane &&
      _moodCardOpen &&
      !_showTeaCard() &&
      NewEntries.isNew(entry.value?.id ?? '');

  /// Two-pane only: a new tea entry asks **Keep it** / **Keep it in the
  /// vault** in a card, before the mood card, as leaving doesn't pop there.
  bool _showTeaCard() {
    final current = entry.value;
    return widget.isTwoPane &&
        current != null &&
        shouldAskToKeepTea(
          current,
          alwaysPrivate: appData.value.alwaysPrivateTea,
        );
  }

  Future<void> _answerTea({required bool keep}) async {
    final current = entry.value;
    if (current?.id == null) return;
    markTeaAnswered(current!.id!);
    if (keep) {
      await keepTea(current);
    } else {
      await keepTeaInVault(current);
    }
    if (mounted) setState(() {});
  }

  Widget _teaCard() {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(8, 4, 8, 8),
      color: theme.colorScheme.surfaceContainerLow,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tea goes in the vault unless you keep it.',
              style: theme.textTheme.titleMedium,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton.icon(
                  onPressed: () => _answerTea(keep: false),
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('Keep it in the vault'),
                ),
                TextButton.icon(
                  onPressed: () => _answerTea(keep: true),
                  icon: const Icon(Icons.check),
                  label: const Text('Keep it'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// **Move to vault** (never asks for the PIN; sets the vault up first if
  /// there is none) or **Take out of vault**.
  Future<void> _moveVault() async {
    final current = entry.value;
    if (current == null) return;
    if (current.isPrivate) {
      final before = current.privacyLevel;
      current.privacyLevel = 0;
      try {
        await JournalEntriesController.instance.saveEntriesToLocalStorage(
          current,
        );
      } catch (e) {
        // * A vault file not here yet: left in the vault, so later saves
        // * still seal it instead of failing as a take-out.
        debugPrint('Could not take an entry out of the vault: $e');
        current.privacyLevel = before;
        if (mounted) setState(() {});
        DialogHelper.errorSnackBar(
          title: "Couldn't take it out of the vault",
          body:
              'Some of its photos or videos aren\'t on this phone yet. '
              'Try again after it syncs.',
        );
        return;
      }
      if (!mounted) return;
      setState(() {});
      DialogHelper.successSnackBar(body: 'Back in your journal');
      return;
    }
    if (!await ensureVaultSetUp() || !mounted) return;
    saveJournal();
    current.privacyLevel = 1;
    await JournalEntriesController.instance.saveEntriesToLocalStorage(current);
    // * Hidden now: close the editor, which seals it if the vault is open.
    _closeEditor();
    DialogHelper.successSnackBar(body: 'Moved to the vault');
  }

  /// Two-pane: a new tea entry left without an answer goes to the vault,
  /// but only if there is one. Without a vault it stays in the journal,
  /// so nothing is hidden with no way to see it.
  void _settleTeaWithoutVault() {
    final current = entry.value;
    if (current == null || _draft) return;
    if (VaultService.instance.state.value != VaultState.none) return;
    if (!shouldAskToKeepTea(current, alwaysPrivate: false)) return;
    unawaited(keepTea(current));
  }

  /// Tea only: a dated heading at the end, cursor under it.
  void _addTeaUpdate() {
    addTeaUpdate(
      _controller,
      now: DateTime.now(),
      lastUpdate: lastTeaUpdate(_controller.document),
    );
    saveJournal();
    _quillFocusNode.requestFocus();
  }

  /// Every save bumps [entryRevision]; media added from the FAB or
  /// by pasting can be what makes a new entry worth asking about.
  Worker? _entriesWorker;

  /// Set on the writer's first scroll: the place map at the bottom loads
  /// only then, so opening an entry never loads one.
  bool _scrolled = false;

  bool _onScroll(ScrollUpdateNotification n) {
    // * depth 0 and vertical: the photo carousel scrolls sideways inside.
    if (!_scrolled &&
        n.depth == 0 &&
        n.metrics.axis == Axis.vertical &&
        n.metrics.pixels > 0) {
      setState(() => _scrolled = true);
    }
    return false;
  }

  /// The place the editor last drew, to rebuild only when it changes.
  String? _shownPlace;

  static String _placeKey(JournalModel? e) =>
      '${e?.latitude},${e?.longitude},${e?.address}';

  void _onEntriesChanged(int _) {
    if (!mounted) return;
    // * Places.stampNew names a new entry's place after it opens: show it.
    final place = _placeKey(entry.value);
    if (place != _shownPlace) {
      _shownPlace = place;
      setState(() {});
    }
    // * Media added from the + button: show it now, not on the next keystroke.
    final current = entry.value;
    final media =
        (current?.images?.length ?? 0) +
        (current?.videos?.length ?? 0) +
        (current?.audio?.length ?? 0);
    if (media != mediaCount.value) setState(() {});
    if (_moodCardOpen || !widget.isTwoPane) return;
    _maybeOpenMoodCard();
    if (_moodCardOpen) setState(() {});
  }

  void _closeMoodCard() {
    final id = entry.value?.id;
    if (id != null) NewEntries.clear(id);
    setState(() => _moodCardOpen = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _saveTimer?.cancel();
    _docChanges?.cancel();
    _entriesWorker?.dispose();
    _draftChanges?.cancel();
    final vaultEditor = _vaultEditor;
    if (vaultEditor != null) VaultService.instance.removeEditor(vaultEditor);
    saveJournal();
    _discardIfBlank();
    _settleTeaWithoutVault();
    // * A waiting entry goes into the vault once no editor shows it.
    if (entry.value?.waitingForVault ?? false) {
      unawaited(VaultService.instance.sealWaitingNow());
    }
    // * Leaving an entry spends its new-entry prompt, as the phone's back
    // * does: otherwise the two-pane card would come back on re-opening.
    // * The phone and JournalPage ask before this runs.
    final id = entry.value?.id;
    if (id != null) NewEntries.clear(id);
    _dictation.dispose();
    _controller.dispose();
    labelController.dispose();
    _quillFocusNode.dispose();
    StreakService.instance.editorClosed();
    super.dispose();
  }

  Future<String?> _handleImagePaste(Uint8List imageBytes) async {
    Analytics.logEvent(
      name: 'image_pasted',
      parameters: {
        'entry_id': entry.value?.id,
        'timestamp': DateTime.now().toIso8601String(),
      },
    );
    var media = XFile.fromData(imageBytes, mimeType: 'image/png');
    var imageList = [];
    if (AppFunctions().isImageFile(media.path)) {
      String name =
          'MA_IMG-${DateTime.now().microsecondsSinceEpoch.toString()}${path.extension(media.path)}';
      // * Before the copy, so a kill in between can't leave an untracked
      // * file behind a rant.
      await DraftEntries.trackIfDraft(entry.value, Filetype.image, [name]);
      var results = await AppFunctions().saveFile(
        isOnline: false,
        file: File(media.path),
        name: name,
        type: Filetype.image,
      );
      if (results != null) {
        imageList.add(name);
      }
    }
    if (imageList.isNotEmpty) {
      entry.value!.images = [...(entry.value!.images ?? []), ...imageList];
      await JournalEntriesController().saveEntriesToLocalStorage(entry.value);
      unawaited(
        Places.instance.fillFromPhotos(entry.value!, imageList.cast<String>()),
      );
      Analytics.logAddMedia(type: FileSelectType.image);
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    // * Streak moments wait until every editor has closed.
    StreakService.instance.editorOpened();
    _controller = QuillController.basic(
      config: QuillControllerConfig(
        // * Image paste is only available through Quill's experimental
        // * clipboard API. Recheck this when upgrading flutter_quill.
        // ignore: experimental_member_use
        clipboardConfig: QuillClipboardConfig(onImagePaste: _handleImagePaste),
      ),
    );
    if (widget.entryId.isNotEmpty) {
      _draft = DraftEntries.isDraft(widget.entryId);
      entry.value = findEntry(widget.entryId);
      _vaultEditor = VaultEditor(
        widget.entryId,
        flush: saveJournal,
        close: _closeEditor,
      );
      VaultService.instance.addEditor(_vaultEditor!);

      String jsonString = entry.value?.json ?? '';
      if (jsonString.isNotEmpty) {
        _controller.document = quillDocumentFromJsonString(jsonString);
      }
    }
    _lastLength = _controller.document.length;
    _hasText = _controller.document.toPlainText().trim().isNotEmpty;
    _maybeOpenMoodCard();
    _controller.addListener(_onTextChanged);
    // * Text changes only, not cursor moves. Typing and dictation count as
    // * touches for the vault's idle lock: keys on the phone's keyboard
    // * never reach the app as taps.
    _docChanges = _controller.document.changes.listen((_) {
      VaultService.instance.touch();
      _scheduleSave();
    });
    WidgetsBinding.instance.addObserver(this);
    if (_draft) {
      _draftChanges = _controller.document.changes.listen(
        (_) => _keepDraftText(),
      );
    }
    _shownPlace = _placeKey(entry.value);
    _entriesWorker = ever(entryRevision, _onEntriesChanged);
  }

  void saveJournal() {
    // * Save when Journal data when disposing.
    // * After a delete, the entry is a tombstone: writing the editor's text
    // * back into it would keep deleted content on disk and in backups.
    if (entry.value == null || entry.value!.isDeleted) return;
    if (_draftTaken) return;
    final jsonString = jsonEncode(_controller.document.toDelta().toJson());
    // * Unchanged: saving would only bump updatedAt, and sync would then send
    // * an entry nobody edited (and older app versions drop fields they
    // * don't know, such as feelings, when they write it back).
    if (jsonString == entry.value!.json) return;
    entry.value!.json = jsonString;
    JournalEntriesController.instance.saveEntriesToLocalStorage(entry.value);
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.bottom, SystemUiOverlay.top],
    );

    return Obx(() {
      mediaCount = RxInt(
        (entry.value?.images?.length ?? 0) +
            (entry.value?.videos?.length ?? 0) +
            (entry.value?.audio?.length ?? 0),
      );
      String title = '';

      if (entry.value != null) {
        title =
            '${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.day)}, ${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.date)} ${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.month)} ${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.year)}';
      } else {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          Navigator.of(context).maybePop();
          DialogHelper.errorSnackBar(top: true, body: 'Entry not found');
        });
      }
      return KeyboardVisibilityBuilder(
        builder: (context, isKeyboardVisible) {
          return Scaffold(
            backgroundColor: Colors.transparent,
            appBar: _journalTopAppBar(title),
            bottomNavigationBar: _journalBottomAppBar(),
            floatingActionButton: !showTextFormat.value
                ? JournalFAB(entry: entry.value!)
                : null,
            floatingActionButtonLocation:
                FloatingActionButtonLocation.endContained,
            body: Stack(
              children: [
                // * Sits outside the scroll view, so scrolling doesn't
                // * repaint it.
                Positioned.fill(child: MoodBackground(entry: entry.value!)),
                Column(
                  children: [
                    Expanded(child: _editorBody(title, isKeyboardVisible)),
                    if (_showTeaCard()) _teaCard(),
                    DictationBar(session: _dictation),
                    if (_showMoodCard())
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 360),
                        child: MoodInlineCard(
                          key: ValueKey(entry.value!.id),
                          entry: entry.value!,
                          onClose: _closeMoodCard,
                          onChanged: () => setState(() {}),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    });
  }

  Widget _editorBody(String title, bool isKeyboardVisible) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final e = entry.value;
        return NotificationListener<ScrollUpdateNotification>(
          onNotification: _onScroll,
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ..._promptArea(),
                if (mediaCount >= 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 8.0),
                    child: JournalCarousel(
                      journalId: widget.entryId,
                      isTwoPane: widget.isTwoPane,
                      title: title,
                    ),
                  ),
                if (mediaCount >= 1)
                  Padding(
                    padding: const EdgeInsets.only(right: 4.0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () {
                            Get.toNamed(
                              RouteClass.journalGrid,
                              arguments: {
                                'entryId': widget.entryId,
                                'title': title,
                                'isTwoPane': widget.isTwoPane,
                              },
                            );
                          },
                          child: const Text('Show all'),
                        ),
                      ],
                    ),
                  ),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: mediaCount >= 1
                        ? constraints.maxHeight < 250
                              ? 0
                              : constraints.maxHeight - 256.0
                        : constraints.maxHeight,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: mediaCount >= 1 ? 200 : 400,
                          maxHeight: double.infinity,
                        ),
                        child: QuillEditor.basic(
                          controller: _controller,
                          focusNode: _quillFocusNode,
                          config: const QuillEditorConfig(
                            scrollPhysics: NeverScrollableScrollPhysics(),
                            scrollable: false,
                            expands: false,
                            placeholder: 'How was your day?',
                            padding: EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 12,
                            ),
                          ),
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!isKeyboardVisible)
                            Padding(
                              padding: const EdgeInsets.all(8.0),
                              child: SizedBox(
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      AppFunctions().formatFirebaseTimestamp(
                                        Timestamp.fromDate(
                                          entry.value!.timestamp!,
                                        ),
                                        TimeFormatType.time,
                                      ),
                                      style: Get.theme.textTheme.labelLarge!
                                          .copyWith(
                                            color:
                                                Get.theme.colorScheme.outline,
                                          ),
                                    ),
                                    if (entry.value?.address?.isNotEmpty ??
                                        false)
                                      Text(
                                        '  .',
                                        style: Get.theme.textTheme.labelLarge!
                                            .copyWith(
                                              color:
                                                  Get.theme.colorScheme.outline,
                                            ),
                                      ),
                                    if (entry.value?.address?.isNotEmpty ??
                                        false)
                                      Expanded(
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            left: 8.0,
                                          ),
                                          child: GestureDetector(
                                            onTap: _editPlace,
                                            child: Text(
                                              '${entry.value?.address}',
                                              style: Get
                                                  .theme
                                                  .textTheme
                                                  .labelLarge!
                                                  .copyWith(
                                                    color: Get
                                                        .theme
                                                        .colorScheme
                                                        .outline,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          if ((entry.value?.labels?.isNotEmpty ?? false) &&
                              !isKeyboardVisible)
                            Padding(
                              padding: const EdgeInsets.all(8.0),
                              child: Wrap(
                                alignment: WrapAlignment.start,
                                spacing: 4.0,
                                runSpacing: 4.0,
                                children: entry.value!.labels!.map((label) {
                                  return InkWell(
                                    onTap: () {
                                      final search = widget.searchController;
                                      if (search == null) return;
                                      if (!widget.isTwoPane) {
                                        Navigator.of(context).maybePop();
                                      }
                                      search.text = 'tags > $label';
                                      search.openView();
                                    },
                                    child: Chip(
                                      label: Text(label),
                                      backgroundColor: Get
                                          .theme
                                          .colorScheme
                                          .secondaryContainer,
                                      labelStyle: Get
                                          .theme
                                          .textTheme
                                          .labelMedium
                                          ?.copyWith(
                                            color: Get
                                                .theme
                                                .colorScheme
                                                .onSecondaryContainer,
                                          ),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                          if ((entry.value?.isTea ?? false) ||
                              (entry.value?.isRant ?? false))
                            PeopleChips(
                              key: ValueKey('people-${entry.value!.id}'),
                              entry: entry.value!,
                            ),
                          _moodRow(),
                        ],
                      ),
                    ],
                  ),
                ),
                // * Below the first screen: it comes into view on scrolling.
                if (!isKeyboardVisible && e != null && hasPlace(e))
                  EntryPlaceMap(
                    lat: e.latitude!,
                    lon: e.longitude!,
                    live: _scrolled,
                    onTap: _editPlace,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// "Mood: Good", or the first feeling's name when there is no score.
  String? _moodLabel() {
    final current = entry.value;
    if (current == null) return null;
    final word = moodWord(current);
    return word == null ? null : 'Mood: $word';
  }

  /// Top bar: an outlined face to add a mood, Nib's face once scored, or a
  /// soft circle in the first feeling's colour when there are only feelings.
  Widget _moodButton() {
    final current = entry.value;
    if (current == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final label = _moodLabel();
    final Widget icon;
    if (moodScore(current.mood) != null) {
      icon = MoodFace(score: current.mood!, size: 30, surface: _appBarColor());
    } else if (label != null) {
      final color = moodColor(current, theme.brightness)!;
      icon = Container(
        width: 26,
        height: 26,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: moodTint(color, _appBarColor()),
          border: Border.all(color: color, width: 1.5),
        ),
      );
    } else {
      icon = const Icon(Icons.add_reaction_outlined);
    }
    return IconButton(
      tooltip: label ?? 'Add a mood',
      onPressed: _openMoodSheet,
      icon: icon,
    );
  }

  /// "Mood: Good. Calm, Tired", or "Mood: Calm" with only feelings.
  static String _moodRowLabel(MoodScore? score, List<Feeling> picked) {
    final names = picked.map((f) => f.label).join(', ');
    if (score == null) return 'Mood: $names';
    return picked.isEmpty
        ? 'Mood: ${score.word}'
        : 'Mood: ${score.word}. $names';
  }

  /// Under the labels: the score's face and word and the picked feelings.
  /// Tapping it opens the mood sheet.
  Widget _moodRow() {
    final current = entry.value;
    if (current == null) return const SizedBox.shrink();
    final score = moodScore(current.mood);
    // * No null-aware elements here: build_runner's parser can't read them.
    final picked = current.feelings
        .map(feelingById)
        .whereType<Feeling>()
        .toList();
    if (score == null && picked.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final surface = theme.colorScheme.surface;
    final textStyle = theme.textTheme.labelMedium?.copyWith(
      color: theme.colorScheme.onSurface,
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Semantics(
        button: true,
        excludeSemantics: true,
        label: _moodRowLabel(score, picked),
        onTap: _openMoodSheet,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: _openMoodSheet,
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (score != null) ...[
                  MoodFace(score: score.value, size: 28),
                  Padding(
                    padding: const EdgeInsets.only(right: 4),
                    child: Text(score.word, style: theme.textTheme.labelLarge),
                  ),
                ],
                for (final f in picked)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: moodTint(
                        moodScore(f.score)!.color(theme.brightness),
                        surface,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(f.label, style: textStyle),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Color _appBarColor() => widget.isTwoPane
      ? Color.lerp(
          Get.theme.colorScheme.surfaceContainerHighest,
          Get.theme.colorScheme.surface,
          0.5,
        )!
      : Get.theme.colorScheme.surfaceContainerHighest;

  AppBar _journalTopAppBar(String title) {
    return AppBar(
      leading: IconButton(
        onPressed: () {
          Navigator.of(context).maybePop();
        },
        icon: const Icon(Icons.arrow_back),
      ),
      title: InkWell(
        onTap: () async {
          bool results = await AppFunctions().changeDate(
            entryId: widget.entryId,
          );
          if (results) {
            setState(() {});
          }
        },
        child: Text(title),
      ),
      centerTitle: false,
      backgroundColor: _appBarColor(),
      elevation: widget.isTwoPane ? 0 : 1,
      actions: [
        if (entry.value?.inVault ?? false)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: VaultLockIcon(size: 18),
          ),
        if ((entry.value?.isTea ?? false) && !_draft)
          IconButton(
            tooltip: 'Add update',
            onPressed: _addTeaUpdate,
            icon: const Icon(Icons.more_time),
          ),
        _moodButton(),
        if (widget.onDone != null)
          TextButton(
            onPressed: () {
              saveJournal();
              widget.onDone!();
            },
            child: const Text('Done'),
          ),
        SizedBox(
          width: 41,
          child: PopupMenuButton(
            padding: const EdgeInsets.all(6),
            itemBuilder: (BuildContext context) {
              // * A draft is kept, kept private or let go from Done.
              final draft = _draft;
              return [
                if (!draft)
                  PopupMenuItem(
                    value: 'pin',
                    child: Text(
                      (entry.value?.pinned ?? false) ? 'Unpin' : 'Pin to top',
                    ),
                  ),
                if (!draft && !(entry.value?.isClip ?? false))
                  PopupMenuItem(
                    value: 'vault',
                    child: Text(
                      (entry.value?.isPrivate ?? false)
                          ? 'Take out of vault'
                          : 'Move to vault',
                    ),
                  ),
                if (appData.value.moodBackgrounds)
                  PopupMenuItem(
                    value: 'background',
                    child: Text(
                      entry.value?.backgroundId == backgroundNone
                          ? 'Show background'
                          : 'Hide background',
                    ),
                  ),
                if (!draft)
                  const PopupMenuItem(value: 'share', child: Text('Share')),
                const PopupMenuItem(value: 'date', child: Text('Change date')),
                const PopupMenuItem(value: 'place', child: Text('Place')),
                if (!draft)
                  const PopupMenuItem(
                    value: 'feedback',
                    child: Text('Give feedback'),
                  ),
                if (!draft)
                  PopupMenuItem(
                    value: 'Delete',
                    child: Text(
                      'Delete entry',
                      style: TextStyle(color: Get.theme.colorScheme.primary),
                    ),
                  ),
              ];
            },
            onSelected: (value) async {
              if (value == 'place') {
                await _editPlace();
              } else if (value == 'pin') {
                final current = entry.value;
                if (current == null) return;
                if (!current.pinned && !canPinAnother(allJournalEntries)) {
                  DialogHelper.infoSnackBar(
                    body:
                        'You can pin up to $maxPinned entries. '
                        'Unpin one first.',
                  );
                  return;
                }
                current.pinned = !current.pinned;
                await JournalEntriesController.instance
                    .saveEntriesToLocalStorage(current);
                setState(() {});
                DialogHelper.successSnackBar(
                  body: current.pinned ? 'Pinned to Home' : 'Unpinned',
                );
              } else if (value == 'vault') {
                await _moveVault();
              } else if (value == 'background') {
                final current = entry.value;
                if (current == null) return;
                current.backgroundId = current.backgroundId == backgroundNone
                    ? null
                    : backgroundNone;
                await JournalEntriesController.instance
                    .saveEntriesToLocalStorage(current);
                setState(() {});
              } else if (value == 'share') {
                saveJournal();
                String text = _controller.document.toPlainText();
                Get.dialog(
                  transitionDuration: const Duration(milliseconds: 100),
                  AlertDialog(
                    title: const Text('Share entry'),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ListTile(
                          title: const Text('Share text'),
                          onTap: () async {
                            Navigator.of(Get.overlayContext!).pop();
                            final result = await ExternalActivity.run(
                              () => Share.share(
                                text,
                                subject: 'Journal Entry: $title',
                              ),
                            );
                            if (result.status != ShareResultStatus.dismissed) {
                              Analytics.logShare(
                                contentType: EntryShareContentType.text,
                                entryId: entry.value!.id!,
                                raw: result.raw,
                              );
                            }
                          },
                        ),
                        if (mediaCount.value != 0)
                          ListTile(
                            title: const Text('Share media'),
                            onTap: () async {
                              Navigator.of(Get.overlayContext!).pop();
                              List<XFile> mediaPaths = [];
                              for (var image in entry.value?.images ?? []) {
                                mediaPaths.add(
                                  XFile(
                                    AppFunctions().getFilePath(
                                          type: Filetype.image,
                                          name: image,
                                        ) ??
                                        '',
                                  ),
                                );
                              }
                              for (var video in entry.value?.videos ?? []) {
                                mediaPaths.add(
                                  XFile(
                                    AppFunctions().getFilePath(
                                          type: Filetype.video,
                                          name: video,
                                        ) ??
                                        '',
                                  ),
                                );
                              }
                              for (var audio in entry.value?.audio ?? []) {
                                mediaPaths.add(
                                  XFile(
                                    AppFunctions().getFilePath(
                                          type: Filetype.audio,
                                          name: audio,
                                        ) ??
                                        '',
                                  ),
                                );
                              }
                              final result = await ExternalActivity.run(
                                () => Share.shareXFiles(
                                  mediaPaths,
                                  subject: 'Journal Entry: $title',
                                ),
                              );
                              if (result.status !=
                                  ShareResultStatus.dismissed) {
                                Analytics.logShare(
                                  contentType: EntryShareContentType.media,
                                  entryId: entry.value!.id!,
                                  raw: result.raw,
                                );
                              }
                            },
                          ),
                        ListTile(
                          title: const Text('Share as PDF'),
                          onTap: () {
                            Navigator.of(Get.overlayContext!).pop();
                            final current = entry.value;
                            if (current != null) sharePdfForEntry(current);
                          },
                        ),
                        ListTile(
                          title: const Text('Customized image'),
                          onTap: () {
                            Get.offAndToNamed(
                              '/imageShareScreen',
                              arguments: {
                                'textController': _controller,
                                'entryId': entry.value!.id!,
                                'date':
                                    '${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.date)} ${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.month)} ${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(entry.value!.timestamp!), TimeFormatType.year)}',
                              },
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                );
              } else if (value == 'date') {
                bool results = await AppFunctions().changeDate(
                  entryId: widget.entryId,
                );
                if (results) {
                  setState(() {});
                }
              } else if (value == 'feedback') {
                saveJournal();
                showFeedbackOverlay();
              } else if (value == 'Delete') {
                bool prompted = false;
                await Get.dialog(
                  AlertDialog(
                    title: const Text('Confirm Deletion'),
                    content: const Text(
                      'Are you sure you want to delete this entry? This action cannot be undone.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () {
                          Navigator.of(Get.overlayContext!).pop();
                        },
                        child: const Text('Cancel'),
                      ),
                      TextButton(
                        onPressed: () {
                          prompted = true;
                          Navigator.of(Get.overlayContext!).pop();
                        },
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (prompted) {
                  if (entry.value?.id?.isNotEmpty ?? false) {
                    await JournalEntriesController.instance.deleteEntry(
                      id: entry.value?.id ?? '',
                    );
                  }
                  // ignore: use_build_context_synchronously
                  Navigator.of(context).maybePop();
                  DialogHelper.successSnackBar(
                    top: true,
                    body: 'The entry has been deleted successfully',
                  );
                }
              }
            },
          ),
        ),
      ],
    );
  }

  BottomAppBar _journalBottomAppBar() => BottomAppBar(
    color: widget.isTwoPane
        ? Color.lerp(
            Get.theme.colorScheme.surfaceContainerHighest,
            Get.theme.colorScheme.surface,
            0.5,
          )
        : Get.theme.colorScheme.surface,
    elevation: widget.isTwoPane ? 0 : 1,
    child: Obx(() {
      return !showTextFormat.value
          ? Row(
              children: [
                FavoriteIconButton(entry: ValueNotifier(entry.value)),
                IconButton(
                  onPressed: () async {
                    bool results = await AppFunctions().updateLabels(
                      entryId: widget.entryId,
                      labelController: labelController,
                    );
                    if (results) {
                      setState(() {});
                    }
                  },
                  icon: const Icon(Icons.tag),
                ),
                IconButton(
                  onPressed: () {
                    showTextFormat.value = !showTextFormat.value;
                    setState(() {});
                  },
                  icon: const Icon(Icons.text_format),
                ),
                DictationMicButton(session: _dictation),
              ],
            )
          : JournalPrimaryToolbar(
              controller: _controller,
              dictation: _dictation,
              entryId: entry.value?.id ?? '',
              toolbarHeight: 50,
              toggleShowTextFormat: () {
                showTextFormat.value = !showTextFormat.value;
                setState(() {});
              },
            );
    }),
  );
}
