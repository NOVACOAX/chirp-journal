import 'dart:math' as math;

import 'package:chirp_journal/screens/map/map_data.dart';
import 'package:flutter/material.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

/// A small, still map of where an entry was written, for the bottom of the
/// editor. Until [live] it is an empty card of the same size, so opening an
/// entry loads no map; the editor makes it live once the writer scrolls.
class EntryPlaceMap extends StatelessWidget {
  const EntryPlaceMap({
    super.key,
    required this.lat,
    required this.lon,
    required this.live,
    this.onTap,
  });

  final double lat;
  final double lon;
  final bool live;
  final VoidCallback? onTap;

  static const height = 160.0;

  /// Tests swap the map out: it is a platform view.
  @visibleForTesting
  static Widget Function(double lat, double lon)? debugMapBuilder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          height: height,
          child: ColoredBox(
            color: theme.colorScheme.surfaceContainerHighest,
            child: live
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      (debugMapBuilder ?? _map)(lat, lon),
                      // * The camera is centred on the place, so the pin is
                      // * the map's middle; its tip sits on the point.
                      Align(
                        alignment: Alignment.center,
                        child: Transform.translate(
                          offset: const Offset(0, -16),
                          child: Icon(
                            Icons.place,
                            size: 32,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      ),
                      Positioned(
                        right: 6,
                        bottom: 4,
                        child: Text(
                          '© OpenStreetMap',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      // * Covers the map so taps and scrolls go to the
                      // * editor, never to the platform view.
                      Positioned.fill(
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(onTap: onTap),
                        ),
                      ),
                    ],
                  )
                : null,
          ),
        ),
      ),
    );
  }

  Widget _map(double lat, double lon) => Builder(
    builder: (context) => MapLibreMap(
      styleString: Theme.of(context).brightness == Brightness.dark
          ? darkStyle
          : lightStyle,
      initialCameraPosition: CameraPosition(target: LatLng(lat, lon), zoom: 13),
      scrollGesturesEnabled: false,
      zoomGesturesEnabled: false,
      rotateGesturesEnabled: false,
      tiltGesturesEnabled: false,
      compassEnabled: false,
      attributionButtonPosition: AttributionButtonPosition.bottomLeft,
      attributionButtonMargins: const math.Point(6, 6),
    ),
  );
}
