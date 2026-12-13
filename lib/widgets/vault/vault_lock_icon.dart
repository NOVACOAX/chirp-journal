import 'package:flutter/material.dart';

/// The small lock on vault entries' rows, cards, Media tiles and editor.
class VaultLockIcon extends StatelessWidget {
  const VaultLockIcon({super.key, this.size = 14, this.color});

  final double size;

  /// Defaults to the theme's outline colour.
  final Color? color;

  @override
  Widget build(BuildContext context) => Icon(
    Icons.lock,
    size: size,
    color: color ?? Theme.of(context).colorScheme.outline,
    semanticLabel: 'In the vault',
  );
}
