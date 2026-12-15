import 'dart:async';

import 'package:chirp_journal/services/ai/ai_indexer.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/server_ai.dart';
import 'package:flutter/material.dart';

/// Asks whether the writer's server may do [use] for this phone, saying what
/// it will see. True once they agreed.
Future<bool> showServerAiSheet(BuildContext context, ServerAiUse use) async {
  final agreed = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => ServerAiSheet(use: use),
  );
  if (agreed != true) return false;
  AiSettings.enabled = true;
  ServerAi.instance.allow(use);
  if (use == ServerAiUse.search) AiIndexer.instance.schedule();
  return ServerAi.instance.allowed(use);
}

class ServerAiSheet extends StatelessWidget {
  const ServerAiSheet({super.key, required this.use});
  final ServerAiUse use;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final host = ServerAi.instance.host ?? 'your server';
    final nib = use == ServerAiUse.nib;
    final sees = nib
        ? [
            'What you say to Nib',
            'Your latest mood and how you tend to write',
            if (AiSettings.nibReadsJournal)
              'Parts of up to three past entries, and people pages, that fit '
                  'what you say',
          ]
        : [
            'The text, moods, labels, people and places of every entry, once',
            'Each entry again when you change it',
            'What you search for, and what you say to Nib',
          ];
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              nib ? 'Talk to Nib on your server?' : 'Search on your server?',
              style: text.titleLarge,
            ),
            const SizedBox(height: 12),
            Text(
              nib
                  ? "This phone can't run Nib, but your server can: $host."
                  : "This phone can't run smart search, but your server can "
                        'get your entries ready for it: $host.',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 16),
            Text('Your server will read', style: text.titleSmall),
            const SizedBox(height: 4),
            for (final s in sees)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('•  ', style: text.bodyMedium),
                    Expanded(child: Text(s, style: text.bodyMedium)),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            Text(
              'Nothing in your vault is sent. The server is made to keep none '
              'of this, but it has to read it to answer, so whoever runs the '
              'server could too. Your synced journal stays encrypted.'
              '${nib ? ' If Nib shows its helpline card, Chirp counts that '
                        'it appeared, not why.' : ''}',
              style: text.bodyMedium,
            ),
            const SizedBox(height: 16),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: const Text('Not now'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(true),
                  child: const Text('Use my server'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Settings › AI: switches for what the writer's server does for this phone.
/// Shows only the uses in [uses] that the server offers or already does.
class ServerAiSwitches extends StatefulWidget {
  const ServerAiSwitches({super.key, required this.uses, this.onChanged});

  /// What this phone can't do itself.
  final List<ServerAiUse> uses;
  final VoidCallback? onChanged;

  @override
  State<ServerAiSwitches> createState() => _ServerAiSwitchesState();
}

class _ServerAiSwitchesState extends State<ServerAiSwitches> {
  bool _offered = false;

  @override
  void initState() {
    super.initState();
    unawaited(_ask());
  }

  Future<void> _ask() async {
    final offered = await ServerAi.instance.offered();
    if (mounted) setState(() => _offered = offered);
  }

  Future<void> _set(ServerAiUse use, bool on) async {
    if (on) {
      await showServerAiSheet(context, use);
    } else {
      ServerAi.instance.disallow(use);
    }
    if (!mounted) return;
    setState(() {});
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) {
    final server = ServerAi.instance;
    final uses = widget.uses.where((u) => _offered || server.allowed(u));
    return Column(
      children: [
        for (final use in uses)
          SwitchListTile(
            value: server.allowed(use),
            onChanged: (v) => _set(use, v),
            title: Text(
              use == ServerAiUse.nib
                  ? 'Nib on your server'
                  : 'Smart search on your server',
            ),
            subtitle: Text(
              server.allowed(use)
                  ? '${server.host} reads what it needs to answer.'
                  : "For what this phone can't run itself.",
            ),
          ),
      ],
    );
  }
}
