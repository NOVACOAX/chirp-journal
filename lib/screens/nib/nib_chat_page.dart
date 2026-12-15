import 'dart:async';

import 'package:chirp_journal/screens/journal/journal_page.dart';
import 'package:chirp_journal/screens/nib/nib_chat_controller.dart';
import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/services/dictation.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/widgets/ai/ai_opt_in_sheet.dart';
import 'package:chirp_journal/widgets/dictation/dictation_bar.dart';
import 'package:chirp_journal/widgets/mood/mood_prompt.dart';
import 'package:chirp_journal/widgets/nib/care_card.dart';
import 'package:chirp_journal/widgets/nib/nib_bubble.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:chirp_journal/widgets/nib/nib_summary_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:get/get.dart';

/// Opens the chat with Nib, asking to download Nib first when needed.
Future<void> openNibChat(BuildContext context) async {
  if (!await ensureAi(context, AiTier.nib)) return;
  await Get.toNamed(RouteClass.nib);
}

/// `/nib`: talk to Nib. Nothing here is stored; leaving offers to save a
/// summary as an entry.
class NibChatPage extends StatefulWidget {
  const NibChatPage({
    super.key,
    this.controller,
    this.dictation,
    this.vaultExists,
    this.showNib = true,
  });

  final NibChatController? controller;
  final Dictation? dictation;
  final bool Function()? vaultExists;

  /// Tests turn off Nib's looping animation.
  final bool showNib;

  @override
  State<NibChatPage> createState() => _NibChatPageState();
}

class _NibChatPageState extends State<NibChatPage> {
  late final NibChatController c = widget.controller ?? NibChatController();
  final nib = NibController();
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _quill = QuillController.basic();
  late final DictationSession _mic = DictationSession(
    dictation: widget.dictation,
    controller: _quill,
  );
  final _workers = <Worker>[];
  bool _wasListening = false;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    _workers
      ..add(ever(c.generating, (_) => _animate()))
      ..add(ever(c.reaction, (_) => _animate()))
      ..add(ever(c.turns, (_) => _toBottom()));
    _mic.addListener(_micChanged);
    c.warmUp();
  }

  @override
  void dispose() {
    for (final w in _workers) {
      w.dispose();
    }
    // * Also ends a warm-up that's still running.
    unawaited(c.stop());
    if (widget.controller == null) c.onClose();
    _mic
      ..removeListener(_micChanged)
      ..dispose();
    _quill.dispose();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _animate() {
    if (!widget.showNib) return;
    final r = c.reaction.value;
    if (c.generating.value && (c.turns.last.text.isEmpty || r == null)) {
      nib.play(NibAnimation.thinking, repeat: true);
    } else if (r != null) {
      nib.play(r.expression);
    }
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (_scroll.hasClients) {
      _scroll.jumpTo(_scroll.position.maxScrollExtent);
    }
  });

  /// The mic sends what was said once listening ends.
  void _micChanged() {
    final listening = _mic.listening;
    if (_wasListening && !listening) {
      final said = _quill.document.toPlainText().trim();
      _quill.clear();
      if (said.isNotEmpty) c.send(said);
    }
    _wasListening = listening;
  }

  void _send() {
    final text = _text.text;
    if (text.trim().isEmpty || c.generating.value) return;
    _text.clear();
    c.send(text);
  }

  bool _vaultExists() =>
      widget.vaultExists?.call() ??
      VaultService.instance.state.value != VaultState.none;

  void _pop() {
    _leaving = true;
    Navigator.of(context).pop();
  }

  /// Done (after one message) or back (after two) asks about a summary.
  Future<void> _leave({required bool done}) async {
    if (_leaving) return;
    final ask = c.writerMessages >= (done ? 1 : 2);
    if (!ask) {
      if (c.generating.value) await c.stop();
      if (mounted) _pop();
      return;
    }
    final result = await showNibSummarySheet(
      context,
      summary: c.summarise(),
      vaultExists: _vaultExists(),
    );
    if (result == null || !mounted) return;
    if (result.choice == NibSummaryChoice.discard) {
      _pop();
      return;
    }
    final id = await saveNibSummary(
      result.text,
      inVault: result.choice == NibSummaryChoice.saveInVault,
    );
    if (!mounted) return;
    _pop();
    final root = Get.context;
    if (root != null && root.mounted) await maybeAskForMood(root, id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave(done: false);
      },
      child: Scaffold(
        appBar: AppBar(
          centerTitle: false,
          title: const Text('Nib'),
          leading: IconButton(
            tooltip: 'Back',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => _leave(done: false),
          ),
          actions: [
            Obx(
              () => TextButton(
                onPressed: c.writerMessages >= 1
                    ? () => _leave(done: true)
                    : null,
                child: const Text('Done'),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            if (widget.showNib)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: NibMascot(controller: nib, size: 96),
              ),
            Expanded(
              child: Obx(
                () => ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: c.turns.length,
                  itemBuilder: (_, i) =>
                      NibBubble(turn: c.turns[i], onOpenEntry: openEntry),
                ),
              ),
            ),
            Obx(
              () => c.resting.value
                  ? Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        'Nib needs a rest, try again later',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            Obx(
              () => c.showCare.value
                  ? CareCard(onClose: () => c.showCare.value = false)
                  : const SizedBox.shrink(),
            ),
            DictationBar(session: _mic),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 4, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _text,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: const InputDecoration(
                          hintText: 'Tell Nib…',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onSubmitted: (_) => _send(),
                      ),
                    ),
                    DictationMicButton(session: _mic),
                    Obx(
                      () => c.generating.value
                          ? IconButton(
                              tooltip: 'Stop',
                              icon: const Icon(Icons.stop_circle_outlined),
                              onPressed: c.stop,
                            )
                          : IconButton(
                              tooltip: 'Send',
                              icon: const Icon(Icons.send),
                              onPressed: _send,
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
