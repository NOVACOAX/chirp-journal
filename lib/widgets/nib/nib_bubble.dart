import 'package:chirp_journal/screens/nib/nib_chat_controller.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

/// One message: Nib's on the left, the writer's on the right. Entries Nib
/// brought up show as chips under the bubble.
class NibBubble extends StatelessWidget {
  const NibBubble({super.key, required this.turn, this.onOpenEntry});

  final NibTurn turn;
  final void Function(String id)? onOpenEntry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final nib = turn.fromNib;
    return Align(
      alignment: nib ? Alignment.centerLeft : Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.8,
        ),
        child: Column(
          crossAxisAlignment: nib
              ? CrossAxisAlignment.start
              : CrossAxisAlignment.end,
          children: [
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: nib
                    ? scheme.surfaceContainerHigh
                    : scheme.primaryContainer,
                borderRadius: BorderRadius.circular(18).copyWith(
                  bottomLeft: nib ? const Radius.circular(4) : null,
                  bottomRight: nib ? null : const Radius.circular(4),
                ),
              ),
              child: turn.text.isEmpty
                  ? const SizedBox(
                      width: 24,
                      child: LinearProgressIndicator(minHeight: 2),
                    )
                  : SelectableText(
                      turn.text,
                      style: TextStyle(
                        color: nib
                            ? scheme.onSurface
                            : scheme.onPrimaryContainer,
                      ),
                    ),
            ),
            if (turn.citedEntryIds.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Wrap(
                  spacing: 6,
                  children: [
                    for (final id in turn.citedEntryIds)
                      ActionChip(
                        avatar: const Icon(Icons.menu_book_outlined, size: 16),
                        label: Text(_label(id)),
                        onPressed: () => onOpenEntry?.call(id),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _label(String id) {
    final t = findEntry(id)?.timestamp;
    return t == null ? 'Entry' : DateFormat('d MMM y').format(t);
  }
}
