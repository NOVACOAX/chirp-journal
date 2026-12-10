import 'package:chirp_journal/services/places.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/places_backfill.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

/// Settings › Location: saving places, naming them, and finding places
/// for old entries from their photos.
class LocationSettingsScreen extends StatefulWidget {
  const LocationSettingsScreen({super.key});

  @override
  State<LocationSettingsScreen> createState() => _LocationSettingsScreenState();
}

/// What to tell the writer when location can't be used.
String? locationNote(LocationAccess a) => switch (a) {
  LocationAccess.granted => null,
  LocationAccess.denied =>
    'Chirp needs location access to save places. Allow it when asked, '
        'or in your phone\'s Settings.',
  LocationAccess.deniedForever =>
    'Location is off for Chirp. Allow it in your phone\'s Settings, then '
        'turn Save places on again.',
  LocationAccess.serviceOff =>
    'Location is turned off on this phone. Turn it on in Settings, then '
        'try again.',
};

class _LocationSettingsScreenState extends State<LocationSettingsScreen> {
  String? _note;
  bool _canOpenSettings = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Places.instance.checkSavePlaces().then((_) {
      if (mounted) setState(() {});
    });
  }

  Future<void> _setSavePlaces(bool on) async {
    if (_busy) return;
    if (!on) {
      await Places.saveAppData(appData.value..saveLocation = false);
      setState(() => _note = null);
      return;
    }
    setState(() => _busy = true);
    final result = await Places.instance.enableSavePlaces();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _note = locationNote(result);
      _canOpenSettings =
          result == LocationAccess.deniedForever ||
          result == LocationAccess.serviceOff;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final data = appData.value;
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        elevation: 2,
        title: const Text('Location'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.place_outlined),
            title: const Text('Save places'),
            subtitle: const Text(
              'New entries remember where you are, and photos you add fill '
              'in a missing place',
            ),
            value: data.saveLocation,
            onChanged: _setSavePlaces,
          ),
          if (_note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _note!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                  if (_canOpenSettings)
                    TextButton(
                      onPressed: () => _note!.contains('turned off')
                          ? Geolocator.openLocationSettings()
                          : Geolocator.openAppSettings(),
                      child: const Text('Open Settings'),
                    ),
                ],
              ),
            ),
          SwitchListTile(
            secondary: const Icon(Icons.travel_explore_outlined),
            title: const Text('Look up place names'),
            subtitle: const Text(
              "Names like \"Westlands, Nairobi\" come from your phone's map "
              'service, which sees the coordinates. Off keeps only '
              'coordinates and names you type.',
            ),
            value: data.lookUpPlaceNames,
            onChanged: (v) async {
              await Places.saveAppData(data..lookUpPlaceNames = v);
              if (mounted) setState(() {});
            },
          ),
          const Divider(),
          const ListTile(
            leading: Icon(Icons.photo_library_outlined),
            title: Text('Find places from your photos'),
            subtitle: Text(
              'Give old entries a place from the location in their photos',
            ),
            onTap: runPhotoBackfillWithUi,
          ),
        ],
      ),
    );
  }
}
