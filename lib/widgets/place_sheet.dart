import 'dart:async';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/map/pick_place_screen.dart';
import 'package:chirp_journal/screens/settings/location_settings.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/places.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

typedef PickPlace = Future<PlaceFix?> Function({PlaceFix? start});

/// Moves [entry] to [fix] and names it (when lookups are on). The old name
/// belonged to the old place, so it goes either way.
Future<void> setPlace(JournalModel entry, PlaceFix fix) async {
  final name = await Places.instance.nameFor(fix.lat, fix.lon);
  entry
    ..latitude = fix.lat
    ..longitude = fix.lon
    ..address = name;
  await JournalEntriesController.instance.saveEntriesToLocalStorage(entry);
}

/// The editor's place sheet: rename, use where the phone is, choose on a
/// map, or remove. Every change saves at once.
Future<void> showPlaceSheet(JournalModel entry, {PickPlace? pick}) =>
    showModalBottomSheet<void>(
      context: Get.overlayContext ?? Get.context!,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(Get.context!).viewInsets.bottom,
          ),
          child: _PlaceSheet(entry: entry, pick: pick ?? pickPlaceOnMap),
        ),
      ),
    );

class _PlaceSheet extends StatefulWidget {
  const _PlaceSheet({required this.entry, required this.pick});

  final JournalModel entry;
  final PickPlace pick;

  @override
  State<_PlaceSheet> createState() => _PlaceSheetState();
}

class _PlaceSheetState extends State<_PlaceSheet> {
  late final TextEditingController _name = TextEditingController(
    text: widget.entry.address ?? '',
  );
  String? _note;
  bool _busy = false;

  JournalModel get _e => widget.entry;

  /// The name as the sheet opened, so closing it can tell a typed change.
  late final String _startName;

  /// Set once a button or submit has saved: closing then saves nothing
  /// more (Remove or a new place must not get the old name back).
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    _startName = _name.text.trim();
  }

  @override
  void dispose() {
    // * Swiping the sheet away keeps a name that was typed but not submitted.
    final typed = _name.text.trim();
    if (!_saved && typed != _startName) unawaited(_applyName(typed));
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() =>
      JournalEntriesController.instance.saveEntriesToLocalStorage(_e);

  void _close() {
    if (mounted) Navigator.of(context).maybePop();
  }

  Future<void> _applyName(String name) {
    _saved = true;
    _e.address = name.isEmpty ? null : name;
    return _save();
  }

  Future<void> _rename(String text) async {
    await _applyName(text.trim());
    _close();
  }

  Future<void> _useHere() async {
    if (_busy) return;
    setState(() => _busy = true);
    final source = Places.instance.source;
    var access = await source.access();
    if (access != LocationAccess.granted) access = await source.request();
    if (access != LocationAccess.granted) {
      if (mounted) {
        setState(() {
          _busy = false;
          _note = locationNote(access);
        });
      }
      return;
    }
    final fix = await source.currentFix();
    if (fix == null) {
      if (mounted) {
        setState(() {
          _busy = false;
          _note =
              "Couldn't find where you are. Try again outside, or "
              'choose on the map.';
        });
      }
      return;
    }
    _saved = true;
    await setPlace(_e, fix);
    _close();
  }

  Future<void> _chooseOnMap() async {
    final lat = _e.latitude, lon = _e.longitude;
    final fix = await widget.pick(
      start: lat != null && lon != null ? PlaceFix(lat, lon) : null,
    );
    if (fix == null) return;
    _saved = true;
    await setPlace(_e, fix);
    _close();
  }

  Future<void> _remove() async {
    _saved = true;
    _e
      ..latitude = null
      ..longitude = null
      ..address = null;
    await _save();
    _close();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasAny = hasPlace(_e) || (_e.address?.trim().isNotEmpty ?? false);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
          child: Text('Place', style: theme.textTheme.titleLarge),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: TextField(
            controller: _name,
            textInputAction: TextInputAction.done,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Name',
              hintText: 'Where was this?',
            ),
            onSubmitted: _rename,
          ),
        ),
        const SizedBox(height: 8),
        ListTile(
          leading: _busy
              ? const SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              : const Icon(Icons.my_location),
          title: const Text('Use where I am now'),
          onTap: _useHere,
        ),
        if (_note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(72, 0, 24, 8),
            child: Text(
              _note!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
        ListTile(
          leading: const Icon(Icons.map_outlined),
          title: const Text('Choose on map'),
          onTap: _chooseOnMap,
        ),
        if (hasAny)
          ListTile(
            leading: const Icon(Icons.location_off_outlined),
            title: const Text('Remove place'),
            onTap: _remove,
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}
