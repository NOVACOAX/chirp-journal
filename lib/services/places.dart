import 'dart:async';
import 'dart:typed_data';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;

/// A point on the map, in degrees.
class PlaceFix {
  const PlaceFix(this.lat, this.lon);
  final double lat;
  final double lon;

  @override
  String toString() => 'PlaceFix($lat, $lon)';
}

enum LocationAccess { granted, denied, deniedForever, serviceOff }

/// Where location comes from. The app uses [DeviceLocationSource]; tests
/// pass a fake.
abstract class LocationSource {
  /// Whether the app may read the location now, without asking.
  Future<LocationAccess> access();

  /// Asks for permission when it can still be asked.
  Future<LocationAccess> request();

  /// The last known position if there is one, else a fresh fix within
  /// [timeout]. Null when neither comes.
  Future<PlaceFix?> currentFix({Duration timeout = const Duration(seconds: 8)});

  /// The phone's geocoder (on Android that asks Google).
  Future<Placemark?> placemark(double lat, double lon);
}

class DeviceLocationSource implements LocationSource {
  @override
  Future<LocationAccess> access() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      return LocationAccess.serviceOff;
    }
    return _map(await Geolocator.checkPermission());
  }

  @override
  Future<LocationAccess> request() async {
    final now = await access();
    if (now != LocationAccess.denied) return now;
    return _map(await Geolocator.requestPermission());
  }

  LocationAccess _map(LocationPermission p) => switch (p) {
    LocationPermission.always ||
    LocationPermission.whileInUse => LocationAccess.granted,
    LocationPermission.deniedForever => LocationAccess.deniedForever,
    _ => LocationAccess.denied,
  };

  @override
  Future<PlaceFix?> currentFix({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    try {
      final last = await Geolocator.getLastKnownPosition();
      if (last != null) return PlaceFix(last.latitude, last.longitude);
      final now = await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: timeout,
        ),
      );
      return PlaceFix(now.latitude, now.longitude);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<Placemark?> placemark(double lat, double lon) async {
    final found = await Geocoding().placemarkFromCoordinates(lat, lon);
    return found.isEmpty ? null : found.first;
  }
}

/// Saving and naming places on entries.
class Places {
  Places(this.source);

  static Places instance = Places(DeviceLocationSource());

  LocationSource source;

  /// Saves app settings. Tests swap this out instead of opening Hive.
  static Future<void> Function(AppData data) saveAppData = (data) async {
    await appDataBox.put('user_data', data);
    appData.refresh();
  };

  /// A short place name for the point, or null when lookups are off or
  /// the lookup fails.
  Future<String?> nameFor(double lat, double lon) async {
    if (!appData.value.lookUpPlaceNames) return null;
    try {
      final p = await source.placemark(lat, lon);
      return p == null ? null : formatPlaceName(p);
    } catch (_) {
      return null;
    }
  }

  /// Asks for permission and turns Save places on if it's granted.
  /// Returns what the permission ended up as.
  Future<LocationAccess> enableSavePlaces() async {
    final result = await source.request();
    if (result == LocationAccess.granted) {
      await saveAppData(appData.value..saveLocation = true);
    }
    return result;
  }

  /// Turns Save places off if permission was taken away since it was
  /// turned on. Returns whether it is on afterwards.
  Future<bool> checkSavePlaces() async {
    if (!appData.value.saveLocation) return false;
    if (await source.access() == LocationAccess.granted) return true;
    await saveAppData(appData.value..saveLocation = false);
    return false;
  }
}

final _houseNumber = RegExp(r'^\d+[a-zA-Z]?$');

/// "Westlands, Nairobi": the neighbourhood or named place, then the town.
String? formatPlaceName(Placemark p) {
  String? clean(String? s) {
    final t = s?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  final street = clean(p.street);
  var name = clean(p.name);
  // * Android often puts the house number or the street itself in `name`.
  if (name != null && (_houseNumber.hasMatch(name) || name == street)) {
    name = null;
  }
  final near = clean(p.subLocality) ?? name;
  final town =
      clean(p.locality) ??
      clean(p.subAdministrativeArea) ??
      clean(p.administrativeArea);
  final parts = <String>[];
  for (final part in [near, town]) {
    if (part != null && !parts.contains(part)) parts.add(part);
  }
  return parts.isEmpty ? null : parts.join(', ');
}

/// GPS from a JPEG's EXIF, or null without one (or at 0,0, which is a
/// camera with no fix rather than a place).
PlaceFix? photoGps(Uint8List jpegBytes) {
  try {
    final exif = img.decodeJpgExif(jpegBytes);
    if (exif == null) return null;
    final gps = exif.gpsIfd;
    final lat = _degrees(gps['GPSLatitude']);
    final lon = _degrees(gps['GPSLongitude']);
    if (lat == null || lon == null) return null;
    final latRef = gps['GPSLatitudeRef']?.toString().trim().toUpperCase();
    final lonRef = gps['GPSLongitudeRef']?.toString().trim().toUpperCase();
    final fix = PlaceFix(
      latRef == 'S' ? -lat.abs() : lat,
      lonRef == 'W' ? -lon.abs() : lon,
    );
    if (fix.lat == 0 && fix.lon == 0) return null;
    if (fix.lat.abs() > 90 || fix.lon.abs() > 180) return null;
    return fix;
  } catch (_) {
    return null;
  }
}

double? _degrees(img.IfdValue? v) {
  if (v == null || v.length == 0) return null;
  if (v.length >= 3) {
    return v.toDouble(0) + v.toDouble(1) / 60 + v.toDouble(2) / 3600;
  }
  final d = v.toDouble();
  return d.isFinite ? d : null;
}
