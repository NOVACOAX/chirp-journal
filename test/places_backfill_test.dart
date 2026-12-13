import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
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

  JournalModel e(String id, {List<String> images = const []}) => JournalModel(
    id: id,
    json: '[{"insert":"$id\\n"}]',
    timestamp: DateTime(2025, 6, 1),
    images: images,
  );

  Future<BackfillResult> run({void Function(int, int)? onProgress}) => places
      .findPlacesFromPhotos(lookupGap: Duration.zero, onProgress: onProgress);

  setUp(() async {
    await h.setUp();
    source = FakeLocationSource(
      placemarkResult: const Placemark(subLocality: 'Kew', locality: 'London'),
    );
    places = Places(source);
    h.photo('kew.jpg', jpegWithGps(51.4787, -0.2956));
    h.photo('nogps.jpg', jpegWithGps(0, 0));
  });
  tearDown(h.tearDown);
  tearDownAll(() async => Hive.close());

  test('fills coordinates from the first photo with GPS', () async {
    await h.save(e('a', images: ['nogps.jpg', 'kew.jpg']));
    final r = await run();
    final a = journalBox.get('a')!;
    expect(a.latitude, closeTo(51.4787, 1e-4));
    expect(a.address, 'Kew, London');
    expect(r.found, 1);
  });

  test('works with Save places off', () async {
    appData.value.saveLocation = false;
    await h.save(e('a', images: ['kew.jpg']));
    await run();
    expect(journalBox.get('a')!.latitude, isNotNull);
  });

  test('never overwrites existing coordinates or a typed address', () async {
    await h.save(
      e('a', images: ['kew.jpg'])
        ..latitude = 1
        ..longitude = 2
        ..address = 'Home',
    );
    await h.save(e('b', images: ['kew.jpg'])..address = 'Typed');
    await run();
    final a = journalBox.get('a')!;
    expect([a.latitude, a.longitude, a.address], [1, 2, 'Home']);
    final b = journalBox.get('b')!;
    expect(b.latitude, closeTo(51.4787, 1e-4));
    expect(b.address, 'Typed');
  });

  test('skips waiting, draft and deleted entries', () async {
    await h.save(e('p', images: ['kew.jpg'])..privacyLevel = 1);
    await h.save(e('ok', images: ['kew.jpg']));
    DraftEntries.start(e('d', images: ['kew.jpg']));
    // * Its own photo: deleting an entry deletes its media.
    h.photo('kew-x.jpg', jpegWithGps(51.4787, -0.2956));
    await h.save(e('x', images: ['kew-x.jpg']));
    await JournalEntriesController.instance.deleteEntry(id: 'x');
    await run();
    expect(journalBox.get('ok')!.latitude, isNotNull);
    expect(journalBox.get('p')!.latitude, isNull);
    expect(DraftEntries.get('d')!.latitude, isNull);
    expect(journalBox.get('x')?.latitude, isNull);
  });

  test(
    'fills a missing address for entries that already have coordinates',
    () async {
      await h.save(
        e('c')
          ..latitude = 51.5
          ..longitude = -0.1,
      );
      final r = await run();
      expect(journalBox.get('c')!.address, 'Kew, London');
      expect(r.named, 1);
    },
  );

  test('fills no address when lookups are off', () async {
    appData.value.lookUpPlaceNames = false;
    await h.save(
      e('c')
        ..latitude = 51.5
        ..longitude = -0.1,
    );
    await h.save(e('a', images: ['kew.jpg']));
    await run();
    expect(journalBox.get('c')!.address, isNull);
    expect(journalBox.get('a')!.latitude, isNotNull);
    expect(journalBox.get('a')!.address, isNull);
    expect(source.placemarkCalls, 0);
  });

  test(
    'bumps updatedAt on changed entries and leaves others untouched',
    () async {
      final changed = await h.save(e('a', images: ['kew.jpg']));
      final same = await h.save(e('b', images: ['nogps.jpg']));
      final changedBefore = changed.updatedAt;
      final sameBefore = same.updatedAt;
      await Future<void>.delayed(const Duration(milliseconds: 2));
      await run();
      expect(journalBox.get('a')!.updatedAt.isAfter(changedBefore), isTrue);
      expect(journalBox.get('b')!.updatedAt, sameBefore);
    },
  );

  test('a failed lookup keeps the coordinates', () async {
    source.placemarkThrows = true;
    await h.save(e('a', images: ['kew.jpg']));
    await run();
    final a = journalBox.get('a')!;
    expect(a.latitude, isNotNull);
    expect(a.address, isNull);
  });

  test('unreadable photo files are skipped', () async {
    h.photo('junk.jpg', [1, 2, 3]);
    await h.save(e('a', images: ['missing.jpg', 'junk.jpg']));
    final r = await run();
    expect(journalBox.get('a')!.latitude, isNull);
    expect(r.checked, 1);
    expect(r.found, 0);
  });

  test('result counts and progress', () async {
    for (final id in ['a', 'b']) {
      await h.save(e(id, images: ['kew.jpg']));
    }
    for (final id in ['c', 'd', 'f']) {
      await h.save(e(id, images: ['nogps.jpg']));
    }
    await h.save(e('none'));
    final progress = <int>[];
    final r = await run(
      onProgress: (done, total) {
        progress.add(done);
        expect(total, 5);
      },
    );
    expect(r.checked, 5);
    expect(r.found, 2);
    expect(progress.last, 5);
  });

  test('Cancel stops the sweep and keeps what it already found', () async {
    for (final id in ['a', 'b', 'c']) {
      h.photo('$id.jpg', jpegWithGps(51.4787, -0.2956));
      await h.save(e(id, images: ['$id.jpg']));
    }
    var cancel = false;
    final r = await places.findPlacesFromPhotos(
      lookupGap: Duration.zero,
      onProgress: (done, _) => cancel = done >= 1,
      isCancelled: () => cancel,
    );
    expect(r.found, 1);
    final placed = [
      'a',
      'b',
      'c',
    ].where((id) => journalBox.get(id)!.latitude != null).length;
    expect(placed, 1);
  });
}
