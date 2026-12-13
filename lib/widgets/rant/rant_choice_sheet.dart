import 'package:flutter/material.dart';

/// What to do with a finished rant.
enum RantChoice { keep, keepInVault, letGo }

/// Asks whether to keep a rant, keep it in the vault, or let it go. With
/// [alwaysPrivate] ("Always put rants in the vault") the two keeps are one,
/// **Keep it (in the vault)**. Null when
/// the sheet is dismissed: the writer goes on writing.
Future<RantChoice?> showRantChoiceSheet(
  BuildContext context, {
  required bool alwaysPrivate,
}) {
  return showModalBottomSheet<RantChoice>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      Widget row(IconData icon, String label, RantChoice choice) => ListTile(
        leading: Icon(icon),
        title: Text(label),
        onTap: () => Navigator.of(context).pop(choice),
      );
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (alwaysPrivate)
              row(
                Icons.lock_outline,
                'Keep it (in the vault)',
                RantChoice.keepInVault,
              )
            else ...[
              row(Icons.check, 'Keep it', RantChoice.keep),
              row(
                Icons.lock_outline,
                'Keep it in the vault',
                RantChoice.keepInVault,
              ),
            ],
            row(Icons.air, 'Let it go', RantChoice.letGo),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}
