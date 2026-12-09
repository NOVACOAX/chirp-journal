import 'package:flutter/material.dart';

/// What to do with a finished rant.
enum RantChoice { keep, keepPrivate, letGo }

/// Asks whether to keep a rant, keep it private, or let it go. With
/// [alwaysPrivate] the two keeps are one, **Keep it (private)**. Null when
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
                'Keep it (private)',
                RantChoice.keepPrivate,
              )
            else ...[
              row(Icons.check, 'Keep it', RantChoice.keep),
              row(
                Icons.lock_outline,
                'Keep it private',
                RantChoice.keepPrivate,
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
