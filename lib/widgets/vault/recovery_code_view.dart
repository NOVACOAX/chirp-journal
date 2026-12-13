import 'package:flutter/material.dart';

/// The recovery code shown once, with no copy button (other apps and
/// keyboards can read the clipboard). To go on, the writer types its last
/// group back.
class RecoveryCodeView extends StatefulWidget {
  const RecoveryCodeView({
    super.key,
    required this.code,
    required this.onConfirmed,
    this.intro,
  });

  final String code;
  final VoidCallback onConfirmed;
  final String? intro;

  @override
  State<RecoveryCodeView> createState() => _RecoveryCodeViewState();
}

class _RecoveryCodeViewState extends State<RecoveryCodeView> {
  final _typed = TextEditingController();
  bool _confirming = false;

  @override
  void dispose() {
    _typed.dispose();
    super.dispose();
  }

  static String _norm(String s) => s
      .toUpperCase()
      .replaceAll(RegExp(r'\s'), '')
      .replaceAll('O', '0')
      .replaceAll(RegExp('[IL]'), '1');

  bool get _matches => _norm(_typed.text) == widget.code.split('-').last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final children = _confirming
        ? [
            Text(
              'Type the last group of your recovery code',
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _typed,
              autofocus: true,
              maxLength: 4,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              textCapitalization: TextCapitalization.characters,
              textAlign: TextAlign.center,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontFamily: 'monospace',
                letterSpacing: 4,
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _matches ? widget.onConfirmed : null,
              child: const Text('Continue'),
            ),
            TextButton(
              onPressed: () => setState(() => _confirming = false),
              child: const Text('Show the code again'),
            ),
          ]
        : [
            Text(
              'Your recovery code',
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            if (widget.intro != null) ...[
              const SizedBox(height: 8),
              Text(widget.intro!, textAlign: TextAlign.center),
            ],
            const SizedBox(height: 24),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: theme.colorScheme.surfaceContainerHighest,
              ),
              child: Text(
                widget.code,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontFamily: 'monospace',
                  letterSpacing: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              'Write this down somewhere only you can find.',
              style: theme.textTheme.titleSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'If you forget your vault PIN, this code is the only way back '
              'in.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => setState(() => _confirming = true),
              child: const Text("I've written it down"),
            ),
          ];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(children: children),
    );
  }
}
