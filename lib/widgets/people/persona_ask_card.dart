import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/personas.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// Home's quiet question, one name at a time: "Want Nib to keep a page
/// about Sam?" Shows nothing unless AI and people pages are on.
class PersonaAskCard extends StatelessWidget {
  const PersonaAskCard({super.key, this.store});

  final PersonaStore? store;

  @override
  Widget build(BuildContext context) {
    final s = store ?? PersonaStore.instance;
    return Obx(() {
      s.version.value;
      if (!s.isOpen || !AiSettings.enabled || !AiSettings.personas) {
        return const SizedBox.shrink();
      }
      final counts = mentionCounts(
        journalEntriesList
            .where((e) => !e.isPrivate)
            .map(SearchSource.fromEntry),
        s.extracted,
      );
      final name = s.nextToAsk(counts);
      if (name == null) return const SizedBox.shrink();
      final n = counts[name]!;
      final theme = Theme.of(context);
      return Card(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "You've written about $name in $n entries. Want Nib to keep a "
                'page about $name?',
                style: theme.textTheme.bodyLarge,
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 4,
                children: [
                  TextButton(
                    onPressed: () => s.never(name),
                    child: Text('Never for $name'),
                  ),
                  TextButton(
                    onPressed: () => s.notNow(name, mentions: n),
                    child: const Text('Not now'),
                  ),
                  FilledButton.tonal(
                    onPressed: () => s.accept(name),
                    child: const Text('Yes'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    });
  }
}
