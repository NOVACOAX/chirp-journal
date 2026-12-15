import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter/material.dart';

/// Nib with a short line for a screen with nothing on it yet. Fixed text,
/// no model.
class NibEmptyState extends StatelessWidget {
  const NibEmptyState({
    super.key,
    required this.motion,
    required this.title,
    this.body,
    this.action,
    this.size = 140,
  });

  final NibMotion motion;
  final String title;
  final String? body;
  final Widget? action;
  final double size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final m = motion;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (m is NibExpression)
              NibMascot.expression(m, size: size)
            else
              NibMascot(animation: m as NibAnimation, size: size),
            const SizedBox(height: 16),
            Text(
              title,
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            if (body != null) ...[
              const SizedBox(height: 8),
              Text(
                body!,
                style: theme.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
            ],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}
