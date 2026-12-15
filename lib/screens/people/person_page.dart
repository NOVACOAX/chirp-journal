import 'dart:async';

import 'package:chirp_journal/screens/journal/journal_page.dart';
import 'package:chirp_journal/services/ai/personas.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:intl/intl.dart';

/// `/person` (argument: persona id): name, the writer's notes, what the
/// journal says, and the entries that name them.
class PersonPage extends StatefulWidget {
  const PersonPage({super.key, this.id});

  final String? id;

  @override
  State<PersonPage> createState() => _PersonPageState();
}

class _PersonPageState extends State<PersonPage> {
  final store = PersonaStore.instance;
  late final String id = widget.id ?? Get.arguments as String;
  late final _notes = TextEditingController(text: store.byId(id)?.notes);
  Timer? _save;
  bool _summarising = false;

  @override
  void initState() {
    super.initState();
    final p = store.byId(id);
    if (p != null && p.summary == null) _summarise();
  }

  @override
  void dispose() {
    _save?.cancel();
    unawaited(store.editNotes(id, _notes.text));
    _notes.dispose();
    super.dispose();
  }

  Future<void> _summarise() async {
    setState(() => _summarising = true);
    await store.refreshSummary(id, entries: journalEntriesList);
    if (mounted) setState(() => _summarising = false);
  }

  Future<void> _rename(Persona p) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _RenameDialog(name: p.name),
    );
    if (name != null && name.trim().isNotEmpty) await store.rename(id, name);
  }

  Future<void> _delete(Persona p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete the page about ${p.name}?'),
        content: const Text(
          "Your notes go too, and Nib won't ask about this name again. Your "
          'entries stay as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    _save?.cancel();
    await store.delete(id);
    if (mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Obx(() {
      store.version.value;
      final p = store.byId(id);
      if (p == null) {
        return Scaffold(appBar: AppBar(), body: const SizedBox.shrink());
      }
      final entries = personaEntries(p, journalEntriesList)
        ..sort((a, b) => b.timestamp!.compareTo(a.timestamp!));
      return Scaffold(
        appBar: AppBar(
          centerTitle: false,
          title: Text(p.name),
          actions: [
            IconButton(
              tooltip: 'Rename',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _rename(p),
            ),
            IconButton(
              tooltip: 'Delete',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _delete(p),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _notes,
              minLines: 2,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: 'Your notes',
                border: OutlineInputBorder(),
              ),
              onChanged: (text) {
                _save?.cancel();
                _save = Timer(
                  const Duration(milliseconds: 800),
                  () => store.editNotes(id, text),
                );
              },
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'What your journal says',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Write it again',
                  icon: const Icon(Icons.refresh),
                  onPressed: _summarising ? null : _summarise,
                ),
              ],
            ),
            if (_summarising)
              const LinearProgressIndicator()
            else
              Text(p.summary ?? 'Nib hasn\'t written anything yet.'),
            if (p.entryIds.isNotEmpty)
              Wrap(
                spacing: 6,
                children: [
                  for (final e in entries.where(
                    (e) => p.entryIds.contains(e.id),
                  ))
                    ActionChip(
                      label: Text(DateFormat('d MMM y').format(e.timestamp!)),
                      onPressed: () => openEntry(e.id!),
                    ),
                ],
              ),
            const SizedBox(height: 24),
            Text(
              entries.length == 1 ? '1 entry' : '${entries.length} entries',
              style: theme.textTheme.titleSmall,
            ),
            for (final e in entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(DateFormat.yMMMEd().format(e.timestamp!)),
                onTap: () => openEntry(e.id!),
              ),
          ],
        ),
      );
    });
  }
}

/// Asks for a new name; pops it, or null on Cancel. Owns its text field,
/// which is still on screen while the dialog fades out.
class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.name});

  final String name;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _name = TextEditingController(text: widget.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Rename'),
    content: TextField(controller: _name, autofocus: true),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context, _name.text),
        child: const Text('Save'),
      ),
    ],
  );
}
