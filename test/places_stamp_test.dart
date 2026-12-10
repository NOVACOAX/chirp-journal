import 'dart:async';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/places.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:hive/hive.dart';

import 'support/fake_location.dart';
import 'support/gps_jpeg.dart';
import 'support/journal_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final h = JournalHarness();
  late FakeLocationSource source;
  late Places places;

  JournalModel fresh(String id, {DateTime? at}) =>
      JournalModel(id: id, timestamp: at ?? DateTime.now());

  setUp(() async {
    await h.setUp();
    appData.value.saveLocation = true;
    source = FakeLocationSource(
      fix: const PlaceFix(-1.2676, 36.8108),
      placemarkResult: const Placemark(subLocality: 'Westlands', locality: 'Nairobi'),
    );
    places = Places(source);
  });
  tearDown(h.tearDown);

  test('stampNew sets coordinates and name when Save places is on', () async {
    await h.save(fresh('a'));
    await places.stampNew('a');
    final e = journalBox.get('a')!;
    expect(e.latitude, -1.2676);
    expect(e.longitude, 36.8108);
    expect(e.address, 'Westlands, Nairobi');
  });

  test('stampNew does nothing when Save places is off', () async {
    appData.value.saveLocation = false;
    await h.save(fresh('a'));
    await places.stampNew('a');
    expect(source.fixCalls, 0);
    expect(journalBox.get('a')!.latitude, isNull);
  });

  test('stampNew does nothing without location permission', () async {
    source.accessResult = LocationAccess.denied;
    await h.save(fresh('a'));
    await places.stampNew('a');
    expect(source.fixCalls, 0);
    expect(journalBox.get('a')!.latitude, isNull);
  });

  test('stampNew skips entries dated another day', () async {
    await h.save(
      fresh('past', at: DateTime.now().subtract(const Duration(days: 3))),
    );
    await places.stampNew('past');
    expect(journalBox.get('past')!.latitude, isNull);
  });

  test('stampNew skips names when lookups are off', () async {
    appData.value.lookUpPlaceNames = false;
    await h.save(fresh('a'));
    await places.stampNew('a');
    final e = journalBox.get('a')!;
    expect(e.latitude, -1.2676);
    expect(e.address, isNull);
  });

  test('stampNew never overwrites a place set meanwhile', () async {
    source.fixGate = Completer<void>();
    await h.save(fresh('a'));
    final stamping = places.stampNew('a');
    final e = findEntry('a')!
      ..latitude = 10
      ..longitude = 20
      ..address = 'Typed';
    await h.save(e);
    source.fixGate!.complete();
    await stamping;
    final saved = journalBox.get('a')!;
    expect(saved.latitude, 10);
    expect(saved.address, 'Typed');
  });

  test('a late fix does not resurrect a discarded entry', () async {
    source.fixGate = Completer<void>();
    await h.save(fresh('a'));
    final stamping = places.stampNew('a');
    await JournalEntriesController.instance.deleteEntry(id: 'a');
    source.fixGate!.complete();
    await stamping;
    final e = journalBox.get('a');
    expect(e == null || e.isDeleted, isTrue);
    expect(e?.latitude, isNull);
    expect(findEntry('a'), isNull);
  });

  test('a stamped rant draft keeps the place in DraftEntries, not Hive', () async {
    DraftEntries.start(fresh('r')..kind = 'rant');
    await places.stampNew('r');
    expect(DraftEntries.get('r')!.latitude, -1.2676);
    expect(journalBox.get('r'), isNull);
  });

  test('an auto-placed empty new entry is still blank', () async {
    await h.save(fresh('a'));
    await places.stampNew('a');
    final e = journalBox.get('a')!;
    expect(e.latitude, isNotNull);
    expect(isBlankEntry(e), isTrue);
  });

  test('fillFromPhotos takes the first photo with GPS', () async {
    h.photo('plain.jpg', jpegWithGps(0, 0));
    h.photo('kew.jpg', jpegWithGps(51.4787, -0.2956));
    h.photo('sydney.jpg', jpegWithGps(-33.8688, 151.2093));
    final e = await h.save(fresh('a')..images = ['plain.jpg', 'kew.jpg']);
    e.images = [...e.images!, 'sydney.jpg'];
    await places.fillFromPhotos(e, ['plain.jpg', 'kew.jpg', 'sydney.jpg']);
    final saved = journalBox.get('a')!;
    expect(saved.latitude, closeTo(51.4787, 1e-4));
    expect(saved.longitude, closeTo(-0.2956, 1e-4));
    expect(saved.address, 'Westlands, Nairobi');
    expect(source.fixCalls, 0);
  });

  test('fillFromPhotos never overwrites', () async {
    h.photo('kew.jpg', jpegWithGps(51.4787, -0.2956));
    final e = await h.save(
      fresh('a')
        ..latitude = 1
        ..longitude = 2,
    );
    await places.fillFromPhotos(e, ['kew.jpg']);
    expect(journalBox.get('a')!.latitude, 1);
  });

  test('fillFromPhotos does nothing when Save places is off', () async {
    appData.value.saveLocation = false;
    h.photo('kew.jpg', jpegWithGps(51.4787, -0.2956));
    final e = await h.save(fresh('a'));
    await places.fillFromPhotos(e, ['kew.jpg']);
    expect(journalBox.get('a')!.latitude, isNull);
  });

  test('fillFromPhotos ignores missing and unreadable files', () async {
    h.photo('junk.jpg', [1, 2, 3]);
    final e = await h.save(fresh('a'));
    await places.fillFromPhotos(e, ['missing.jpg', 'junk.jpg']);
    expect(journalBox.get('a')!.latitude, isNull);
  });

  test('stamping bumps updatedAt so sync sends it', () async {
    final e = await h.save(fresh('a'));
    final before = e.updatedAt;
    await Future<void>.delayed(const Duration(milliseconds: 2));
    await places.stampNew('a');
    expect(journalBox.get('a')!.updatedAt.isAfter(before), isTrue);
  });

  tearDownAll(() async => Hive.close());
}
