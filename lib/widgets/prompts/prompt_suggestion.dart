import 'package:chirp_journal/services/prompt_library.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';

/// A prompt offered on a new, empty entry. Never blocks typing.
class PromptSuggestion extends StatelessWidget {
  const PromptSuggestion({
    super.key,
    required this.prompt,
    required this.onShuffle,
    required this.onUse,
  });

  final Prompt prompt;
  final VoidCallback onShuffle;
  final VoidCallback onUse;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
      child: Card.outlined(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const ExcludeSemantics(
                child: NibMascot(animation: NibAnimation.thinking, size: 44),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 6, right: 4),
                      child: Text(
                        prompt.text,
                        style: theme.textTheme.bodyLarge,
                      ),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        IconButton(
                          tooltip: 'Another prompt',
                          onPressed: onShuffle,
                          icon: const Icon(Icons.shuffle),
                        ),
                        TextButton(
                          onPressed: onUse,
                          child: const Text('Use this'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
