import 'dart:async';
import 'dart:math';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/journal/journal_page.dart';
import 'package:chirp_journal/screens/map/map_data.dart';
import 'package:chirp_journal/screens/map/stack_sheet.dart';
import 'package:chirp_journal/screens/settings/location_settings.dart';
import 'package:chirp_journal/services/places.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:chirp_journal/widgets/places_backfill.dart';
import 'package:chirp_journal/widgets/vault/vault_close_guard.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:maplibre_gl/maplibre_gl.dart';

typedef MapBuilder =
    Widget Function(BuildContext context, List<JournalModel> entries);

/// Every entry with a place, on an OpenStreetMap map. Nearby pins group
/// into numbered stacks that split as you zoom in.
class MapScreen extends StatelessWidget {
  const MapScreen({super.key, this.mapBuilder});

  /// For tests: draws instead of the real map, which needs a platform view.
  final MapBuilder? mapBuilder;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Text('Map'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (value) {
              if (value == 'photos') runPhotoBackfillWithUi();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(
                value: 'photos',
                child: Text('Find places from your photos'),
              ),
            ],
          ),
        ],
      ),
      body: Obx(() {
        // * Read both so the screen follows entry and settings changes.
        appData.value;
        final entries = mappableEntries(allJournalEntries);
        if (entries.isEmpty) return const _EmptyMap();
        return (mapBuilder ?? _buildMap)(context, entries);
      }),
    );
  }

  static Widget _buildMap(BuildContext context, List<JournalModel> entries) =>
      EntriesMap(entries: entries);
}

class _EmptyMap extends StatefulWidget {
  const _EmptyMap();

  @override
  State<_EmptyMap> createState() => _EmptyMapState();
}

class _EmptyMapState extends State<_EmptyMap> {
  String? _note;

  Future<void> _turnOn() async {
    final result = await Places.instance.enableSavePlaces();
    if (mounted) setState(() => _note = locationNote(result));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const NibMascot(
              animation: NibAnimation.peek,
              size: 140,
              key: Key('map-empty-nib'),
            ),
            const SizedBox(height: 16),
            Text(
              'No places yet',
              style: theme.textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Entries with a place show up here. Turn on Save places to '
              'remember where you write, or find places in the photos '
              'you\'ve already added.',
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            if (!appData.value.saveLocation) ...[
              FilledButton(
                onPressed: _turnOn,
                child: const Text('Turn on Save places'),
              ),
              const SizedBox(height: 8),
            ],
            if (_note != null && !appData.value.saveLocation)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _note!,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            const OutlinedButton(
              onPressed: runPhotoBackfillWithUi,
              child: Text('Find places from your photos'),
            ),
          ],
        ),
      ),
    );
  }
}

String _hex(Color c) {
  String two(double v) =>
      (v * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return '#${two(c.r)}${two(c.g)}${two(c.b)}';
}

/// The real map: MapLibre with OpenFreeMap tiles and a clustered source.
class EntriesMap extends StatefulWidget {
  const EntriesMap({super.key, required this.entries});

  final List<JournalModel> entries;

  @override
  State<EntriesMap> createState() => _EntriesMapState();
}

class _EntriesMapState extends State<EntriesMap> {
  static const _source = 'entries';
  static const _stacks = 'entry-stacks';
  static const _counts = 'entry-counts';
  static const _pins = 'entry-pins';

  MapLibreMapController? _map;
  bool _styleReady = false;
  bool? _located;

  @override
  void initState() {
    super.initState();
    Places.instance.source.access().then((a) {
      if (mounted) setState(() => _located = a == LocationAccess.granted);
    });
  }

  @override
  void didUpdateWidget(EntriesMap old) {
    super.didUpdateWidget(old);
    if (_styleReady && old.entries != widget.entries) {
      _map?.setGeoJsonSource(_source, entriesGeoJson(widget.entries));
    }
  }

  @override
  void dispose() {
    _map?.onFeatureTapped.clear();
    super.dispose();
  }

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null || !mounted) return;
    final scheme = Theme.of(context).colorScheme;
    final accent = _hex(scheme.primary), onAccent = _hex(scheme.onPrimary);
    await map.addSource(
      _source,
      GeojsonSourceProperties(
        data: entriesGeoJson(widget.entries),
        cluster: true,
        clusterRadius: 50,
        clusterMaxZoom: 16,
      ),
    );
    await map.addCircleLayer(
      _source,
      _stacks,
      CircleLayerProperties(
        circleColor: accent,
        circleRadius: [
          'step',
          ['get', 'point_count'],
          18,
          10,
          22,
          50,
          28,
        ],
        circleStrokeColor: '#ffffff',
        circleStrokeWidth: 2,
      ),
      filter: ['has', 'point_count'],
    );
    await map.addSymbolLayer(
      _source,
      _counts,
      SymbolLayerProperties(
        textField: ['get', 'point_count_abbreviated'],
        textFont: [mapFont],
        textSize: 13,
        textColor: onAccent,
        textAllowOverlap: true,
        textIgnorePlacement: true,
      ),
      filter: ['has', 'point_count'],
    );
    await map.addCircleLayer(
      _source,
      _pins,
      CircleLayerProperties(
        circleColor: accent,
        circleRadius: 7,
        circleStrokeColor: '#ffffff',
        circleStrokeWidth: 2,
      ),
      filter: [
        '!',
        ['has', 'point_count'],
      ],
    );
    _styleReady = true;
    await _openingView();
  }

  Future<void> _openingView() async {
    final map = _map;
    if (map == null) return;
    if (_located ?? false) {
      final fix = await Places.instance.source.currentFix();
      if (fix != null) {
        await map.moveCamera(
          CameraUpdate.newLatLngZoom(LatLng(fix.lat, fix.lon), 11),
        );
        return;
      }
    }
    final b = pinBounds(widget.entries);
    if (b == null) return;
    if (b.south == b.north && b.west == b.east) {
      await map.moveCamera(
        CameraUpdate.newLatLngZoom(LatLng(b.south, b.west), 11),
      );
      return;
    }
    await map.moveCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(b.south, b.west),
          northeast: LatLng(b.north, b.east),
        ),
        left: 48,
        top: 48,
        right: 48,
        bottom: 48,
      ),
    );
  }

  Future<void> _onTap(
    Point<double> point,
    LatLng latLng,
    String id,
    String layerId,
    Annotation? _,
  ) async {
    final map = _map;
    if (map == null) return;
    if (layerId == _pins) {
      final hits = await map.queryRenderedFeatures(point, [_pins], null);
      final entryId = _prop(hits, 'id')?.toString() ?? id;
      if (entryId.isNotEmpty) unawaited(openEntry(entryId));
      return;
    }
    if (layerId == _stacks || layerId == _counts) {
      final hits = await map.queryRenderedFeatures(point, [_stacks], null);
      final count = (_prop(hits, 'point_count') as num?)?.toInt();
      final centre = _point(hits) ?? (latLng.latitude, latLng.longitude);
      if (count == null || !mounted) return;
      final members = nearestEntries(
        widget.entries,
        lat: centre.$1,
        lon: centre.$2,
        count: count,
      );
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => VaultCloseGuard(
          entries: members,
          child: SafeArea(child: StackSheet(entries: members)),
        ),
      );
    }
  }

  Object? _prop(List hits, String key) {
    for (final h in hits) {
      if (h is Map && h['properties'] is Map) {
        final v = (h['properties'] as Map)[key];
        if (v != null) return v;
      }
    }
    return null;
  }

  (double, double)? _point(List hits) {
    for (final h in hits) {
      if (h is! Map) continue;
      final g = h['geometry'];
      if (g is Map && g['coordinates'] is List) {
        final c = g['coordinates'] as List;
        if (c.length >= 2 && c[0] is num && c[1] is num) {
          return ((c[1] as num).toDouble(), (c[0] as num).toDouble());
        }
      }
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final located = _located;
    if (located == null) return const SizedBox.expand();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final theme = Theme.of(context);
    return Stack(
      children: [
        MapLibreMap(
          styleString: dark ? darkStyle : lightStyle,
          initialCameraPosition: const CameraPosition(
            target: LatLng(20, 0),
            zoom: 1,
          ),
          myLocationEnabled: located,
          myLocationRenderMode: MyLocationRenderMode.normal,
          rotateGesturesEnabled: false,
          tiltGesturesEnabled: false,
          compassEnabled: false,
          onMapCreated: (c) {
            _map = c;
            c.onFeatureTapped.add(_onTap);
          },
          onStyleLoadedCallback: _onStyleLoaded,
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
    );
  }
}
