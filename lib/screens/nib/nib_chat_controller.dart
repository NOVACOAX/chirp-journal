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
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/services/share_intake.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/nib/care_card.dart';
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
       _recallOverride = recall,
       _style =
           style ??
           (() => styleFrom(
             journalEntriesList
                 .where((e) => !e.isPrivate)
                 .map(SearchSource.fromEntry),
           )),
       _latestMoodOverride = latestMood {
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
  final NibRecall? _recallOverride;
  final StyleCard Function() _style;
  final int? Function()? _latestMoodOverride;

  /// This talk goes to the writer's server, which never gets anything from
  /// the vault, open or not.
  late final Future<bool> _onServer = _ai.chatsOnServer();

  Future<List<Excerpt>> _recall(String message) async => _recallOverride != null
      ? _recallOverride(message)
      : nib_memory.recall(message, includeVault: !await _onServer);

  final turns = <NibTurn>[].obs;
  final generating = false.obs;
  final reaction = Rxn<NibReaction>();
  final showCare = false.obs;

  /// The model couldn't load or failed: "Nib needs a rest".
  final resting = false.obs;

  /// Written care replies given so far, so they don't repeat at once.
  var _careReplies = 0;

  int get writerMessages => turns.where((t) => !t.fromNib).length;

  /// What the model reads: the talk without the greeting, which is fixed
  /// text the model would only copy.
  List<ChatMessage> _history() => [
    for (final t in turns.skip(1))
      if (!t.hidden) ChatMessage(t.fromNib ? 'assistant' : 'user', t.text),
  ];

  /// The same for the whole talk, so the model reads it only once.
  late final Future<String> _system = () async {
    final onServer = await _onServer;
    return nibSystemPrompt(
      style: _style(),
      latestMood: _latestMoodOverride != null
          ? _latestMoodOverride()
          : recentMood(includeVault: !onServer),
    );
  }();
  Future<void>? _warming;

  /// Gets Nib ready while the writer is still typing.
  void warmUp() => _warming ??= () async {
    await _ai.warmChat(
      buildContext(
        system: await _system,
        excerpts: const [],
        examples: nibExamples,
        turns: const [],
      ),
      allowServer: await _onServer,
    );
  }();

  /// Sends [text] and streams Nib's reply into a new last turn.
  Future<void> send(String text) async {
    text = text.trim();
    if (text.isEmpty || generating.value) return;
    turns.add(NibTurn(fromNib: false, text: text));
    resting.value = false;
    final care = careCheck(text);
    if (care.level != CareLevel.none && !showCare.value) {
      showCare.value = true;
      Analytics.logEvent(name: careCardEvent);
    }
    if (care.level == CareLevel.danger) {
      final replies = nibCareReplies[care.lang]!;
      // * Gentle concern; love's heart eyes look wrong here.
      reaction.value = NibReaction.sad;
      turns.add(
        NibTurn(fromNib: true, text: replies[_careReplies++ % replies.length]),
      );
      return;
    }
    generating.value = true;
    turns.add(const NibTurn(fromNib: true, text: ''));
    // * Nothing from the past for a very low message: it would bring up old
    // * hurt, and it's when the model most often says the notes back.
    final excerpts = care.level == CareLevel.none
        ? await _recall(text)
        : const <Excerpt>[];
    final messages = buildContext(
      system: await _system,
      excerpts: excerpts,
      examples: nibExamples,
      turns: _history()..removeLast(),
    );
    await _warming;
    final raw = StringBuffer();
    try {
      await for (final piece in _ai.chat(
        messages,
        allowServer: await _onServer,
      )) {
        raw.write(piece);
        _show(raw.toString(), excerpts, text);
      }
      _show(raw.toString(), excerpts, text, done: true);
      if (turns.last.text.isEmpty) turns.removeLast();
    } catch (_) {
      if (turns.last.fromNib && turns.last.text.isEmpty) turns.removeLast();
      resting.value = true;
    } finally {
      generating.value = false;
    }
  }

  void _show(
    String raw,
    List<Excerpt> excerpts,
    String said, {
    bool done = false,
  }) {
    // * Hold back a tag that hasn't closed yet, so "[cur" never shows.
    final open = raw.lastIndexOf('[');
    if (open > raw.lastIndexOf(']')) raw = raw.substring(0, open);
    final reply = parseReply(raw, excerpts.length);
    for (final n in reply.citations) {
      if (excerpts[n - 1].inVault) _vaultIds.add(excerpts[n - 1].entryId);
    }
    if (reply.reaction != null) reaction.value = reply.reaction;
    var text = withoutParroting(reply.text, said, done: done);
    if (done && text.isEmpty && reply.text.isNotEmpty) text = nibListening;
    turns[turns.length - 1] = NibTurn(
      fromNib: true,
      text: text,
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
      system: summaryRequest(),
      excerpts: const [],
      examples: summaryExample,
      turns: [
        ChatMessage(
          'user',
          turns.where((t) => !t.fromNib).map((t) => t.text).join('\n'),
        ),
      ],
      maxTokens: 320,
    );
    final raw = StringBuffer();
    try {
      await for (final piece in _ai.chat(
        messages,
        maxTokens: 320,
        allowServer: await _onServer,
      )) {
        raw.write(piece);
      }
    } catch (_) {
      return null;
    }
    // * In case the model still writes it as a transcript.
    final text = parseReply(raw.toString(), 0).text
        .split('\n')
        .where((line) => !line.trimLeft().startsWith('Nib:'))
        .map((line) => line.replaceFirst(RegExp(r'^\s*Me:\s*'), ''))
        .join('\n')
        .trim();
    return text.isEmpty ? null : text;
  }
}

/// The newest mood from the last two days, if any. Without [includeVault]
/// the moods of open vault entries don't count.
int? recentMood({bool includeVault = true}) {
  final since = DateTime.now().subtract(const Duration(days: 2));
  JournalModel? latest;
  for (final e in journalEntriesList) {
    final t = e.timestamp;
    if (e.mood == null || t == null || t.isBefore(since)) continue;
    if (e.isPrivate && !includeVault) continue;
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
