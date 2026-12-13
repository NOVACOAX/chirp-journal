import 'dart:math' as math;

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/draft_entries.dart';

/// OpenFreeMap styles: free, no key, app use allowed, OpenStreetMap data.
const lightStyle = 'https://tiles.openfreemap.org/styles/positron';
const darkStyle = 'https://tiles.openfreemap.org/styles/dark';

/// The font the styles ship glyphs for, used for stack counts.
const mapFont = 'Noto Sans Bold';

/// Entries that get a pin: kept, with a real place, and nothing the vault
/// hides (opened vault entries pin while the vault is open).
List<JournalModel> mappableEntries(Iterable<JournalModel> all) => [
  for (final e in all)
    if (_mappable(e)) e,
];

bool _mappable(JournalModel e) {
  final id = e.id, lat = e.latitude, lon = e.longitude;
  if (id == null || lat == null || lon == null) return false;
  if (e.isDeleted || e.hiddenByVault || e.isClip || DraftEntries.isDraft(id)) {
    return false;
  }
  if (lat == 0 && lon == 0) return false;
  return lat.abs() <= 90 && lon.abs() <= 180;
}

/// One GeoJSON point per entry, `[longitude, latitude]` as GeoJSON wants.
Map<String, dynamic> entriesGeoJson(List<JournalModel> entries) => {
  'type': 'FeatureCollection',
  'features': [
    for (final e in entries)
      {
        'type': 'Feature',
        'id': e.id,
        'properties': {
          'id': e.id,
          't': e.timestamp?.millisecondsSinceEpoch ?? 0,
        },
        'geometry': {
          'type': 'Point',
          'coordinates': [e.longitude, e.latitude],
        },
      },
  ],
};

/// Ids, newest first.
List<String> stackOrder(List<JournalModel> entries) {
  final sorted = [...entries]
    ..sort((a, b) {
      final at = a.timestamp, bt = b.timestamp;
      if (at == null || bt == null) return at == null ? 1 : -1;
      return bt.compareTo(at);
    });
  return [for (final e in sorted) e.id!];
}

/// The [count] entries closest to a stack's centre: the stack's members,
/// since the map groups nearby pins into the stack drawn at their middle.
List<JournalModel> nearestEntries(
  List<JournalModel> entries, {
  required double lat,
  required double lon,
  required int count,
}) {
  double distance(JournalModel e) {
    // * Equirectangular is plenty for ranking points near one another.
    var dLon = (e.longitude! - lon).abs();
    if (dLon > 180) dLon = 360 - dLon;
    final x = dLon * math.cos((e.latitude! + lat) / 2 * math.pi / 180);
    final y = e.latitude! - lat;
    return x * x + y * y;
  }

  final sorted = [...entries]
    ..sort((a, b) => distance(a).compareTo(distance(b)));
  return sorted.take(count).toList();
}

class PinBounds {
  const PinBounds(this.south, this.west, this.north, this.east);
  final double south, west, north, east;
}

/// The box around every pin, or null with none.
PinBounds? pinBounds(List<JournalModel> entries) {
  if (entries.isEmpty) return null;
  var s = 90.0, w = 180.0, n = -90.0, e = -180.0;
  for (final x in entries) {
    s = math.min(s, x.latitude!);
    n = math.max(n, x.latitude!);
    w = math.min(w, x.longitude!);
    e = math.max(e, x.longitude!);
  }
  return PinBounds(s, w, n, e);
}
