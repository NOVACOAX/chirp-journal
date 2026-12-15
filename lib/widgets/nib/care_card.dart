import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// The Firebase event for the card appearing. It carries no details.
const careCardEvent = 'nib_care_card_shown';

/// Shown above the composer when a message may mean the writer is in
/// danger. Never blocks the chat. Firebase is told only that it appeared
/// ([careCardEvent]), never why or what was written.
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
            const SizedBox(height: 8),
            Text(
              "Nib is an AI, not a doctor, therapist or lawyer. It can't give "
              'medical, legal or any other advice, it can get things wrong, '
              "and it can't contact anyone for you.",
              style: theme.textTheme.bodySmall,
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
