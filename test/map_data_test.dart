import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/map/map_data.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:flutter_test/flutter_test.dart';

JournalModel _e(
  String id, {
  double? lat,
  double? lon,
  int privacy = 0,
  DateTime? at,
}) => JournalModel(
  id: id,
  json: '[]',
  timestamp: at ?? DateTime(2026, 12, 1),
  latitude: lat,
  longitude: lon,
  privacyLevel: privacy,
);

void main() {
  setUp(DraftEntries.reset);
  tearDown(DraftEntries.reset);

  test('mappableEntries keeps only live, public, placed entries', () {
    final draft = _e('draft', lat: 1, lon: 1);
    DraftEntries.start(draft);
    final all = [
      _e('ok', lat: -1.26, lon: 36.8),
      _e('private', lat: 1, lon: 1, privacy: 1),
      draft,
      _e('gone', lat: 1, lon: 1)..markDeleted(DateTime(2026, 12, 2)),
      _e('none'),
      _e('half', lat: 1),
      _e('zero', lat: 0, lon: 0),
      _e('far', lat: 91, lon: 10),
      _e('wide', lat: 10, lon: 181),
    ];
    expect(mappableEntries(all).map((e) => e.id), ['ok']);
  });

  test('entriesGeoJson puts longitude first', () {
    final json = entriesGeoJson([
      _e('a', lat: -1.26, lon: 36.8, at: DateTime(2026, 12, 1, 9)),
    ]);
    expect(json['type'], 'FeatureCollection');
    final f = (json['features'] as List).single as Map;
    expect(f['id'], 'a');
    expect(f['geometry'], {
      'type': 'Point',
      'coordinates': [36.8, -1.26],
    });
    expect((f['properties'] as Map)['id'], 'a');
    expect(
      (f['properties'] as Map)['t'],
      DateTime(2026, 12, 1, 9).millisecondsSinceEpoch,
    );
  });

  test('stackOrder lists newest first', () {
    final ids = stackOrder([
      _e('old', at: DateTime(2026, 1, 1)),
      _e('new', at: DateTime(2026, 12, 1)),
      _e('mid', at: DateTime(2026, 6, 1)),
    ]);
    expect(ids, ['new', 'mid', 'old']);
  });

  test('nearestEntries picks the count closest to the stack centre', () {
    final entries = [
      _e('here1', lat: -1.2600, lon: 36.8000),
      _e('here2', lat: -1.2610, lon: 36.8010),
      _e('near', lat: -1.3000, lon: 36.8500),
      _e('abroad', lat: 51.5, lon: -0.12),
    ];
    final picked = nearestEntries(
      entries,
      lat: -1.2605,
      lon: 36.8005,
      count: 2,
    );
    expect(picked.map((e) => e.id), unorderedEquals(['here1', 'here2']));
    expect(
      nearestEntries(entries, lat: -1.26, lon: 36.8, count: 3).map((e) => e.id),
      unorderedEquals(['here1', 'here2', 'near']),
    );
    expect(nearestEntries(entries, lat: 0, lon: 0, count: 10), hasLength(4));
  });

  test('nearestEntries wraps around the date line', () {
    final entries = [
      _e('east', lat: 0, lon: 179.9),
      _e('west', lat: 0, lon: -179.9),
      _e('greenwich', lat: 0, lon: 0),
    ];
    expect(
      nearestEntries(entries, lat: 0, lon: 180, count: 2).map((e) => e.id),
      unorderedEquals(['east', 'west']),
    );
  });

  test('bounds covers every pin', () {
    final b = pinBounds([_e('a', lat: -1, lon: 36), _e('b', lat: 2, lon: 30)])!;
    expect([b.south, b.west, b.north, b.east], [-1, 30, 2, 36]);
    expect(pinBounds([]), isNull);
  });

  test('clips are never on the map', () {
    final clip = JournalModel(
      id: 'c',
      timestamp: DateTime(2026, 4, 2),
      latitude: 1,
      longitude: 2,
      kind: 'clip',
    );
    expect(mappableEntries([clip]), isEmpty);
  });
}
