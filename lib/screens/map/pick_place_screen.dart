import 'package:chirp_journal/screens/map/map_data.dart';
import 'package:chirp_journal/services/places.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

/// Opens a map with a crosshair; Done returns the point under it, back
/// returns null.
Future<PlaceFix?> pickPlaceOnMap({PlaceFix? start}) async {
  var from = start;
  if (from == null &&
      await Places.instance.source.access() == LocationAccess.granted) {
    from = await Places.instance.source.currentFix();
  }
  return Get.to<PlaceFix>(() => PickPlaceScreen(start: from));
}

class PickPlaceScreen extends StatefulWidget {
  const PickPlaceScreen({super.key, this.start});

  final PlaceFix? start;

  @override
  State<PickPlaceScreen> createState() => _PickPlaceScreenState();
}

class _PickPlaceScreenState extends State<PickPlaceScreen> {
  MapLibreMapController? _map;

  void _done() {
    final target = _map?.cameraPosition?.target;
    if (target == null) return;
    Navigator.of(context).pop(PlaceFix(target.latitude, target.longitude));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final start = widget.start;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Choose on map'),
        actions: [TextButton(onPressed: _done, child: const Text('Done'))],
      ),
      body: Stack(
        alignment: Alignment.center,
        children: [
          MapLibreMap(
            styleString: theme.brightness == Brightness.dark
                ? darkStyle
                : lightStyle,
            initialCameraPosition: CameraPosition(
              target: start == null
                  ? const LatLng(20, 0)
                  : LatLng(start.lat, start.lon),
              zoom: start == null ? 1 : 14,
            ),
            trackCameraPosition: true,
            rotateGesturesEnabled: false,
            tiltGesturesEnabled: false,
            onMapCreated: (c) => _map = c,
          ),
          IgnorePointer(
            child: Icon(
              Icons.add,
              size: 36,
              color: theme.colorScheme.primary,
              shadows: const [Shadow(color: Colors.white, blurRadius: 4)],
            ),
          ),
          Positioned(
            right: 8,
            bottom: 8,
            child: IgnorePointer(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'OpenFreeMap © OpenMapTiles © OpenStreetMap contributors',
                  style: theme.textTheme.labelSmall,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
