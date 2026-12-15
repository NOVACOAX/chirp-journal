import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Shown above the composer when a message may mean the writer is in
/// danger. Never blocks the chat; nothing about it is logged.
class CareCard extends StatelessWidget {
  const CareCard({super.key, this.onClose});

  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    "You don't have to go through this alone",
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (onClose != null)
                  IconButton(
                    tooltip: 'Close',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: onClose,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Talking to someone can help. Find a free, confidential '
              'helpline near you. If you are in danger right now, call your '
              'local emergency number.',
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => launchUrl(
                  Uri.parse('https://findahelpline.com'),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('Find a helpline'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
