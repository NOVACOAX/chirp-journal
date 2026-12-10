import 'dart:typed_data';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/services/places.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:image/image.dart' as img;
// ignore: implementation_imports
import 'package:image/src/util/rational.dart' as img_r;

import 'support/fake_location.dart';

/// A small JPEG whose EXIF GPS holds [lat]/[lon] as degrees, minutes and
/// seconds, the way phone cameras write it.
Uint8List jpegWithGps(double lat, double lon) {
  final image = img.Image(width: 8, height: 8);
  List<img_r.Rational> dms(double v) {
    final a = v.abs();
    final d = a.floor();
    final m = ((a - d) * 60).floor();
    final s = ((a - d) * 60 - m) * 60;
    return [
      img_r.Rational(d, 1),
      img_r.Rational(m, 1),
      img_r.Rational((s * 10000).round(), 10000),
    ];
  }

  final gps = image.exif.gpsIfd;
  gps['GPSLatitudeRef'] = img.IfdValueAscii(lat < 0 ? 'S' : 'N');
  gps['GPSLatitude'] = img.IfdValueRational.list(dms(lat));
  gps['GPSLongitudeRef'] = img.IfdValueAscii(lon < 0 ? 'W' : 'E');
  gps['GPSLongitude'] = img.IfdValueRational.list(dms(lon));
  return img.encodeJpg(image);
}

void main() {
  setUp(() => appData.value = AppData());

  test('formatPlaceName prefers sub-locality then locality', () {
    expect(
      formatPlaceName(const Placemark(subLocality: 'Westlands', locality: 'Nairobi')),
      'Westlands, Nairobi',
    );
    expect(
      formatPlaceName(const Placemark(name: 'Kew Gardens', locality: 'London')),
      'Kew Gardens, London',
    );
    expect(
      formatPlaceName(const Placemark(administrativeArea: 'Rift Valley')),
      'Rift Valley',
    );
    expect(formatPlaceName(const Placemark()), isNull);
  });

  test('formatPlaceName skips house numbers and duplicates', () {
    expect(
      formatPlaceName(
        const Placemark(name: '12', street: 'Main St', locality: 'Leeds'),
      ),
      'Leeds',
    );
    expect(
      formatPlaceName(
        const Placemark(name: '12 Main St', street: '12 Main St', locality: 'Leeds'),
      ),
      'Leeds',
    );
    expect(
      formatPlaceName(const Placemark(subLocality: 'Leeds', locality: 'Leeds')),
      'Leeds',
    );
  });

  test('photoGps reads north-west and south-east', () {
    final london = photoGps(jpegWithGps(51.5074, -0.1278))!;
    expect(london.lat, closeTo(51.5074, 1e-4));
    expect(london.lon, closeTo(-0.1278, 1e-4));
    final sydney = photoGps(jpegWithGps(-33.8688, 151.2093))!;
    expect(sydney.lat, closeTo(-33.8688, 1e-4));
    expect(sydney.lon, closeTo(151.2093, 1e-4));
  });

  test('photoGps returns null without GPS, for 0,0 and for non-JPEG bytes', () {
    expect(photoGps(img.encodeJpg(img.Image(width: 4, height: 4))), isNull);
    expect(photoGps(jpegWithGps(0, 0)), isNull);
    expect(photoGps(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('nameFor returns null when lookups are off', () async {
    final source = FakeLocationSource(
      placemarkResult: const Placemark(locality: 'Nairobi'),
    );
    final places = Places(source);
    appData.value.lookUpPlaceNames = false;
    expect(await places.nameFor(-1.26, 36.8), isNull);
    expect(source.placemarkCalls, 0);
    appData.value.lookUpPlaceNames = true;
    expect(await places.nameFor(-1.26, 36.8), 'Nairobi');
  });

  test('nameFor returns null when the lookup fails', () async {
    final places = Places(FakeLocationSource(placemarkThrows: true));
    expect(await places.nameFor(1, 1), isNull);
  });
}
