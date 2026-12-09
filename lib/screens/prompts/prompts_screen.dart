import 'package:chirp_journal/services/app_actions.dart';
import 'package:chirp_journal/services/prompt_library.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';

/// Every writing prompt, by topic. Tapping one starts an entry from it.
class PromptsScreen extends StatelessWidget {
  const PromptsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Text('Prompts'),
        leading: IconButton(
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: CustomScrollView(
        slivers: [
          for (final topic in PromptTopic.values) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
                child: Text(
                  topic.title,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ),
            SliverList.list(
              children: [
                for (final p in prompts.where((p) => p.topic == topic))
                  ListTile(
                    title: Text(p.text),
                    trailing: const Icon(Icons.edit_outlined, size: 20),
                    onTap: () => AppActions.startEntryFromPrompt(
                      p.id,
                      button: NewEntryButtonType.prompt,
                      overCurrentScreen: true,
                    ),
                  ),
              ],
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ],
      ),
    );
  }
}
