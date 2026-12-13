import 'package:flutter/material.dart';

/// The small lock on vault entries' rows, cards and editor.
class VaultLockIcon extends StatelessWidget {
  const VaultLockIcon({super.key, this.size = 14});

  final double size;

  @override
  Widget build(BuildContext context) => Icon(
    Icons.lock,
    size: size,
    color: Theme.of(context).colorScheme.outline,
    semanticLabel: 'In the vault',
  );
}
