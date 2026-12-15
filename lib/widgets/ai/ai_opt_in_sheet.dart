import 'package:chirp_journal/services/ai/ai_downloads.dart';
import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/model_downloader.dart';
import 'package:chirp_journal/services/ai/server_ai.dart';
import 'package:chirp_journal/widgets/ai/server_ai_sheet.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Makes sure [tier] is on and can run: downloaded, or done by the writer's
/// server when this phone can't. Asks first when it isn't; true only once
/// it can be used.
Future<bool> ensureAi(BuildContext context, AiTier tier) async {
  final downloads = AiDownloads.instance;
  await downloads.refresh();
  final server = ServerAi.instance, use = ServerAiUse.of(tier);
  if (AiSettings.enabled &&
      (downloads.tierReady(tier) || server.allowed(use))) {
    return true;
  }
  if (!downloads.tierReady(tier) &&
      ServerAi.isFor(downloads.support(tier)) &&
      await server.offered()) {
    return context.mounted && await showServerAiSheet(context, use);
  }
  if (!context.mounted) return false;
  final ready = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => AiOptInSheet(tier: tier),
  );
  return ready ?? false;
}

class AiOptInSheet extends StatefulWidget {
  const AiOptInSheet({super.key, required this.tier});
  final AiTier tier;

  @override
  State<AiOptInSheet> createState() => _AiOptInSheetState();
}

class _AiOptInSheetState extends State<AiOptInSheet> {
  final downloads = AiDownloads.instance;
  bool _started = false;
  DownloadError? _error;

  Future<void> _download() async {
    setState(() {
      _started = true;
      _error = null;
    });
    AiSettings.enabled = true;
    final error = await downloads.downloadTier(widget.tier);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _error = error);
    }
  }

  String _errorText(DownloadError e) => switch (e) {
    DownloadError.mobileDataOff =>
      'Connect to Wi-Fi, or allow mobile data in Settings › AI.',
    DownloadError.noSpace => 'There isn\'t enough free space on this phone.',
    DownloadError.hashMismatch => 'The download was damaged. Try again.',
    DownloadError.network => 'The download stopped. Try again.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = tierBytes(
      widget.tier,
      cactusOk: downloads.device.value?.cactusOk ?? true,
    );
    final reason = supportReason(
      downloads.support(widget.tier),
      widget.tier,
      size,
    );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Nib runs on your phone', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Text(
              'Nib and smart search run on this phone. Chirp '
              'downloads the models once from Hugging Face '
              '(${sizeLabel(size)}). Nothing you write is sent anywhere. If '
              'Nib shows its helpline card, Chirp counts that it appeared, '
              'not why.',
              style: theme.textTheme.bodyMedium,
            ),
            if (reason != null) ...[
              const SizedBox(height: 12),
              Text(reason, style: TextStyle(color: theme.colorScheme.error)),
            ],
            if (_started) ...[
              const SizedBox(height: 16),
              Obx(() {
                for (final s in downloads.status.values) {
                  s.value; // listen
                }
                return LinearProgressIndicator(
                  value: downloads.tierProgress(widget.tier),
                );
              }),
            ],
            if (_error case final e?) ...[
              const SizedBox(height: 12),
              Text(
                _errorText(e),
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 16),
            // * Wraps onto two lines when the buttons don't fit side by side.
            OverflowBar(
              alignment: MainAxisAlignment.end,
              overflowAlignment: OverflowBarAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  child: Text(
                    _started && _error == null
                        ? 'Keep going in the background'
                        : 'Not now',
                  ),
                ),
                if (reason == null && (!_started || _error != null))
                  FilledButton(
                    onPressed: _download,
                    child: Text(
                      AiSettings.mobileData ? 'Download' : 'Download on Wi-Fi',
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
