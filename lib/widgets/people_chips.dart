import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/tea.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';

/// The people in a tea or rant entry: a chip each, which can be removed,
/// and **+ Add**, which opens a name field with names used before.
/// Changes save through the controller (drafts stay in memory).
class PeopleChips extends StatefulWidget {
  const PeopleChips({super.key, required this.entry, this.onChanged});

  final JournalModel entry;

  /// After each saved change.
  final VoidCallback? onChanged;

  @override
  State<PeopleChips> createState() => _PeopleChipsState();
}

class _PeopleChipsState extends State<PeopleChips> {
  final TextEditingController _field = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _adding = false;

  /// Names used before, worked out when the field opens.
  List<String> _known = const [];

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _save(List<String> people) async {
    widget.entry.people = people;
    await JournalEntriesController.instance.saveEntriesToLocalStorage(
      widget.entry,
    );
    widget.onChanged?.call();
  }

  void _remove(String name) {
    setState(() {});
    _save([...widget.entry.people]..remove(name));
  }

  void _open() {
    // * Names from hidden vault entries would give them away.
    _known = knownPeople(
      allJournalEntries.where((e) => !e.hiddenByVault),
    ).toList();
    setState(() => _adding = true);
  }

  void _close() {
    _field.clear();
    setState(() => _adding = false);
  }

  void _add(String name) {
    final people = addPerson(widget.entry.people, name);
    _close();
    if (people.length != widget.entry.people.length) _save(people);
  }

  List<String> _suggestions() {
    final typed = _field.text.trim().toLowerCase();
    final added = widget.entry.people.map((p) => p.toLowerCase()).toSet();
    return _known
        .where((name) => !added.contains(name.toLowerCase()))
        .where((name) => name.toLowerCase().contains(typed))
        .take(8)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final suggestions = _adding ? _suggestions() : const <String>[];
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final name in widget.entry.people)
                InputChip(
                  avatar: const Icon(Icons.person_outline, size: 18),
                  label: Text(name),
                  deleteButtonTooltipMessage: 'Remove $name',
                  onDeleted: () => _remove(name),
                ),
              if (_adding)
                SizedBox(
                  width: 200,
                  child: TextField(
                    controller: _field,
                    focusNode: _focus,
                    autofocus: true,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      isDense: true,
                      hintText: 'Name',
                      suffixIcon: IconButton(
                        tooltip: 'Cancel',
                        onPressed: _close,
                        icon: const Icon(Icons.close, size: 18),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: _add,
                  ),
                )
              else
                ActionChip(
                  avatar: const Icon(Icons.add, size: 18),
                  label: const Text('Add'),
                  tooltip: 'Add a person',
                  onPressed: _open,
                ),
            ],
          ),
          if (suggestions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final name in suggestions)
                    ActionChip(
                      label: Text(name),
                      labelStyle: theme.textTheme.labelMedium,
                      onPressed: () => _add(name),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
