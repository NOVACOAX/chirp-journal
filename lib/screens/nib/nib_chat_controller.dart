import 'dart:async';
import 'dart:math';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/care_check.dart';
import 'package:chirp_journal/services/ai/chat_context.dart';
import 'package:chirp_journal/services/ai/nib_memory.dart' as nib_memory;
import 'package:chirp_journal/services/ai/nib_reply.dart';
import 'package:chirp_journal/services/ai/nib_voice.dart';
import 'package:chirp_journal/services/ai/style_card.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/services/share_intake.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:get/get.dart';

/// What a reply made with a vault entry shows once the vault locks.
const String vaultHiddenText = 'Hidden while the vault is locked.';

/// One message in the chat with Nib.
class NibTurn {
  const NibTurn({
    required this.fromNib,
    required this.text,
    this.citedEntryIds = const [],
    this.usedVault = false,
    this.hidden = false,
  });

  final bool fromNib;
  final String text;

  /// Past entries Nib brought up, shown as chips under the bubble.
  final List<String> citedEntryIds;

  /// Nib had a vault entry in mind for this reply.
  final bool usedVault;

  /// Hidden since the vault locked: shows [vaultHiddenText] and is left out
  /// of what Nib reads next.
  final bool hidden;
}

/// Past entries that may help Nib reply to [message] (Nib memory).
typedef NibRecall = Future<List<Excerpt>> Function(String message);

/// A talk with Nib. Lives only while the chat screen is open: the
/// transcript is never stored, only the summary the writer chooses to save.
class NibChatController extends GetxController {
  NibChatController({
    AiService? ai,
    DateTime Function()? now,
    Random? random,
    NibRecall? recall,
    StyleCard Function()? style,
    int? Function()? latestMood,
    Stream<void>? vaultLocked,
  }) : _ai = ai ?? AiService.instance,
       _recall = recall ?? ((m) => nib_memory.recall(m)),
       _style =
           style ??
           (() => styleFrom(
             journalEntriesList
                 .where((e) => !e.isPrivate)
                 .map(SearchSource.fromEntry),
           )),
       _latestMood = latestMood ?? recentMood {
    final when = (now ?? DateTime.now)();
    turns.add(
      NibTurn(fromNib: true, text: nibGreeting(when, random ?? Random())),
    );
    _locked = (vaultLocked ?? _vaultLocks()).listen((_) => _dropVault());
  }

  static Stream<void> _vaultLocks() =>
      VaultService.instance.state.stream.where((s) => s == VaultState.locked);

  late final StreamSubscription<void> _locked;

  /// Vault entries Nib brought up; their chips go when the vault locks.
  final _vaultIds = <String>{};

  void _dropVault() {
    for (var i = 0; i < turns.length; i++) {
      final t = turns[i];
      if (!t.usedVault && !t.citedEntryIds.any(_vaultIds.contains)) continue;
      turns[i] = NibTurn(
        fromNib: t.fromNib,
        text: t.usedVault ? vaultHiddenText : t.text,
        citedEntryIds: [
          for (final id in t.citedEntryIds)
            if (!_vaultIds.contains(id)) id,
        ],
        hidden: t.usedVault,
      );
    }
    _vaultIds.clear();
  }

  @override
  void onClose() {
    _locked.cancel();
    super.onClose();
  }

  final AiService _ai;
  final NibRecall _recall;
  final StyleCard Function() _style;
  final int? Function() _latestMood;

  final turns = <NibTurn>[].obs;
  final generating = false.obs;
  final reaction = Rxn<NibReaction>();
  final showCare = false.obs;

  /// The model couldn't load or failed: "Nib needs a rest".
  final resting = false.obs;

  int get writerMessages => turns.where((t) => !t.fromNib).length;

  List<ChatMessage> _history() => [
    for (final t in turns)
      if (!t.hidden) ChatMessage(t.fromNib ? 'assistant' : 'user', t.text),
  ];

  /// Sends [text] and streams Nib's reply into a new last turn.
  Future<void> send(String text) async {
    text = text.trim();
    if (text.isEmpty || generating.value) return;
    turns.add(NibTurn(fromNib: false, text: text));
    if (needsCare(text, 'en')) showCare.value = true;
    generating.value = true;
    resting.value = false;
    turns.add(const NibTurn(fromNib: true, text: ''));
    final excerpts = await _recall(text);
    final messages = buildContext(
      system: nibSystemPrompt(style: _style(), latestMood: _latestMood()),
      excerpts: excerpts,
      turns: _history()..removeLast(),
    );
    final raw = StringBuffer();
    try {
      await for (final piece in _ai.chat(messages)) {
        raw.write(piece);
        _show(raw.toString(), excerpts);
      }
      if (turns.last.text.isEmpty) turns.removeLast();
    } catch (_) {
      if (turns.last.fromNib && turns.last.text.isEmpty) turns.removeLast();
      resting.value = true;
    } finally {
      generating.value = false;
    }
  }

  void _show(String raw, List<Excerpt> excerpts) {
    // * Hold back a tag that hasn't closed yet, so "[cur" never shows.
    final open = raw.lastIndexOf('[');
    if (open > raw.lastIndexOf(']')) raw = raw.substring(0, open);
    final reply = parseReply(raw, excerpts.length);
    for (final n in reply.citations) {
      if (excerpts[n - 1].inVault) _vaultIds.add(excerpts[n - 1].entryId);
    }
    if (reply.reaction != null) reaction.value = reply.reaction;
    turns[turns.length - 1] = NibTurn(
      fromNib: true,
      text: reply.text,
      usedVault: excerpts.any((e) => e.inVault),
      citedEntryIds: [
        for (final n in reply.citations)
          if (excerpts[n - 1].entryId.isNotEmpty) excerpts[n - 1].entryId,
      ],
    );
  }

  Future<void> stop() => _ai.stopChat();

  /// A first-person summary of the talk, or null when Nib can't write one.
  Future<String?> summarise() async {
    if (generating.value) await stop();
    final messages = buildContext(
      system: nibSystemPrompt(style: _style()),
      excerpts: const [],
      turns: [..._history(), ChatMessage('user', summaryRequest())],
      maxTokens: 320,
    );
    final raw = StringBuffer();
    try {
      await for (final piece in _ai.chat(messages, maxTokens: 320)) {
        raw.write(piece);
      }
    } catch (_) {
      return null;
    }
    final text = parseReply(raw.toString(), 0).text;
    return text.isEmpty ? null : text;
  }
}

/// The newest mood from the last two days, if any.
int? recentMood() {
  final since = DateTime.now().subtract(const Duration(days: 2));
  JournalModel? latest;
  for (final e in journalEntriesList) {
    final t = e.timestamp;
    if (e.mood == null || t == null || t.isBefore(since)) continue;
    if (latest == null || t.isAfter(latest.timestamp!)) latest = e;
  }
  return latest?.mood;
}

/// Saves [text] as a new entry (`kind: 'nib'`). In the vault it waits and
/// is sealed like a tea kept in the vault. Returns the new entry's id.
Future<String> saveNibSummary(String text, {required bool inVault}) async {
  final now = DateTime.now();
  final entry = JournalModel(
    id: now.microsecondsSinceEpoch.toString(),
    timestamp: now,
    kind: 'nib',
    privacyLevel: inVault ? 1 : 0,
    json: sharedDeltaJson(text.trim()),
  );
  NewEntries.mark(entry.id!);
  await JournalEntriesController.instance.saveEntriesToLocalStorage(entry);
  return entry.id!;
}
