import 'package:flutter/material.dart';

enum NibSummaryChoice { save, saveInVault, discard }

typedef NibSummaryResult = ({NibSummaryChoice choice, String text});

/// The end of a talk: Nib's summary, editable, with Save / Save in the
/// vault (only when [vaultExists]) / Don't save. Null when dismissed.
Future<NibSummaryResult?> showNibSummarySheet(
  BuildContext context, {
  required Future<String?> summary,
  required bool vaultExists,
}) => showModalBottomSheet<NibSummaryResult>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => NibSummarySheet(summary: summary, vaultExists: vaultExists),
);

class NibSummarySheet extends StatefulWidget {
  const NibSummarySheet({
    super.key,
    required this.summary,
    required this.vaultExists,
  });

  final Future<String?> summary;
  final bool vaultExists;

  @override
  State<NibSummarySheet> createState() => _NibSummarySheetState();
}

class _NibSummarySheetState extends State<NibSummarySheet> {
  final _text = TextEditingController();
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    widget.summary.then((s) {
      if (!mounted) return;
      setState(() {
        _text.text = s ?? '';
        _loading = false;
      });
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done(NibSummaryChoice choice) =>
      Navigator.of(context).pop((choice: choice, text: _text.text.trim()));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canSave = !_loading && _text.text.trim().isNotEmpty;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Keep this talk?', style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Nib wrote it up as an entry. Change anything you like.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else
                TextField(
                  controller: _text,
                  minLines: 3,
                  maxLines: 10,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    hintText: 'Write a line about today',
                  ),
                ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => _done(NibSummaryChoice.discard),
                    child: const Text("Don't save"),
                  ),
                  if (widget.vaultExists)
                    OutlinedButton(
                      onPressed: canSave
                          ? () => _done(NibSummaryChoice.saveInVault)
                          : null,
                      child: const Text('Save in the vault'),
                    ),
                  FilledButton(
                    onPressed: canSave
                        ? () => _done(NibSummaryChoice.save)
                        : null,
                    child: const Text('Save'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
