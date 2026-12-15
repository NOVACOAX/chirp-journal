import 'package:chirp_journal/services/ai/ai_downloads.dart';
import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/server_ai.dart';
import 'package:chirp_journal/services/dictation.dart';
import 'package:chirp_journal/widgets/ai/server_ai_sheet.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Settings › AI: the master switch, the two downloads, what the writer's
/// server does instead and what Nib may do.
class AiSettingsScreen extends StatefulWidget {
  const AiSettingsScreen({super.key});

  @override
  State<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends State<AiSettingsScreen> {
  final downloads = AiDownloads.instance;

  @override
  void initState() {
    super.initState();
    downloads.refresh().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _setEnabled(bool on) async {
    await setAiEnabled(on);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final on = AiSettings.enabled;
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        elevation: 2,
        title: const Text('AI'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SwitchListTile(
            value: on,
            onChanged: _setEnabled,
            title: const Text('Use AI'),
            subtitle: Text(
              ServerAiUse.values.any(ServerAi.instance.allowed)
                  ? 'Your own server does what this phone can\'t run. Nothing '
                        'goes to anyone else.'
                  : 'Nib and smart search run on this phone. Nothing you '
                        'write leaves it.',
            ),
          ),
          if (!on) _Leftovers(downloads: downloads),
          if (on) ...[
            const Divider(),
            _TierTile(
              tier: AiTier.light,
              title: 'Dictation and smart search',
              downloads: downloads,
            ),
            _TierTile(tier: AiTier.nib, title: 'Nib', downloads: downloads),
            Obx(() {
              downloads.device.value;
              final uses = [
                for (final tier in AiTier.values)
                  if (!downloads.tierReady(tier) &&
                      // * Allowed already: a consent restored from another
                      // * phone's backup can still be taken back here.
                      (ServerAi.isFor(downloads.support(tier)) ||
                          ServerAi.instance.allowed(ServerAiUse.of(tier))))
                    ServerAiUse.of(tier),
              ];
              if (uses.isEmpty) return const SizedBox.shrink();
              return ServerAiSwitches(
                uses: uses,
                onChanged: () => setState(() {}),
              );
            }),
            SwitchListTile(
              value: AiSettings.mobileData,
              onChanged: (v) => setState(() => AiSettings.mobileData = v),
              title: const Text('Download on mobile data'),
            ),
            const Divider(),
            SwitchListTile(
              value: AiSettings.nibReadsJournal,
              onChanged: (v) => setState(() => AiSettings.nibReadsJournal = v),
              title: const Text('Nib can read my journal'),
              subtitle: const Text(
                'Nib looks back at past entries to remember what you said.',
              ),
            ),
            SwitchListTile(
              value: AiSettings.personas,
              onChanged: (v) => setState(() => AiSettings.personas = v),
              title: const Text('Nib keeps pages about people'),
              subtitle: Obx(
                () => Text(
                  ServerAi.isFor(downloads.support(AiTier.nib))
                      ? 'Nib only makes these on phones that can run Nib.'
                      : 'Nib always asks before making one.',
                ),
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text('Dictation', style: theme.textTheme.titleSmall),
            ),
            RadioGroup<DictationEngine>(
              groupValue: AiSettings.dictationEngine,
              onChanged: (e) {
                if (e != null) setState(() => AiSettings.dictationEngine = e);
              },
              child: const Column(
                children: [
                  RadioListTile(
                    value: DictationEngine.automatic,
                    title: Text('Automatic'),
                    subtitle: Text(
                      "The phone's recognizer when it can listen offline, "
                      "otherwise Chirp's.",
                    ),
                  ),
                  RadioListTile(
                    value: DictationEngine.phone,
                    title: Text("The phone's"),
                  ),
                  RadioListTile(
                    value: DictationEngine.whistle,
                    title: Text("Chirp's (Whistle)"),
                    subtitle: Text(
                      'English, German, French, Spanish, Italian, Dutch, '
                      'Polish.',
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// With AI off: the downloaded files that are still on the phone, so the
/// writer can get the space back. Nothing when there are none.
class _Leftovers extends StatelessWidget {
  const _Leftovers({required this.downloads});

  final AiDownloads downloads;

  @override
  Widget build(BuildContext context) => Obx(() {
    final bytes = downloads.status.values.fold<int>(
      0,
      (sum, s) => sum + s.value.received,
    );
    if (bytes == 0) return const SizedBox.shrink();
    return ListTile(
      title: const Text('Downloaded AI files'),
      subtitle: Text('Still on this phone · ${sizeLabel(bytes)}'),
      trailing: TextButton(
        // * The light tier is what Nib builds on: this deletes both.
        onPressed: () => downloads.deleteTier(AiTier.light),
        child: const Text('Delete'),
      ),
    );
  });
}

class _TierTile extends StatelessWidget {
  const _TierTile({
    required this.tier,
    required this.title,
    required this.downloads,
  });

  final AiTier tier;
  final String title;
  final AiDownloads downloads;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Obx(() {
      downloads.device.value;
      for (final s in downloads.status.values) {
        s.value;
      }
      final cactusOk = downloads.device.value?.cactusOk ?? true;
      final size = tier == AiTier.nib
          ? aiModel('chat').bytes
          : tierBytes(AiTier.light, cactusOk: cactusOk);
      final reason = supportReason(
        downloads.support(tier),
        tier,
        tierBytes(tier, cactusOk: cactusOk),
      );
      final ready = downloads.tierReady(tier);
      final busy = downloads.tierDownloading(tier);
      final String status;
      if (reason != null && !ready) {
        status = reason;
      } else if (ready) {
        status = 'Ready · ${sizeLabel(size)}';
      } else if (busy) {
        status = 'Downloading ${(downloads.tierProgress(tier) * 100).round()}%';
      } else {
        status = 'Not downloaded · ${sizeLabel(size)}';
      }
      return ListTile(
        enabled: reason == null || ready,
        title: Text(title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              status,
              style: reason != null && !ready
                  ? TextStyle(color: theme.disabledColor)
                  : null,
            ),
            if (busy)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: LinearProgressIndicator(
                  value: downloads.tierProgress(tier),
                ),
              ),
          ],
        ),
        trailing: ready
            ? TextButton(
                onPressed: () => downloads.deleteTier(tier),
                child: const Text('Delete'),
              )
            : busy
            ? TextButton(
                onPressed: () => downloads.cancelAll(),
                child: const Text('Pause'),
              )
            : reason == null
            ? TextButton(
                onPressed: () => downloads.downloadTier(tier),
                child: const Text('Download'),
              )
            : null,
      );
    });
  }
}
