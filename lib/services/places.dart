import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/draft_entries.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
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
    return _map(await ExternalActivity.run(Geolocator.requestPermission));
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

  /// Gives the new entry [entryId] the phone's position, when Save places
  /// is on and the entry is dated today (a calendar entry for another day
  /// wasn't written here). The fix can take seconds, so the entry is looked
  /// up again before writing: one discarded or let go meanwhile stays gone,
  /// and a place set meanwhile is kept.
  Future<void> stampNew(String entryId) async {
    try {
      if (!appData.value.saveLocation) return;
      final start = findEntry(entryId);
      if (start == null || start.isDeleted || hasPlace(start)) return;
      if (!_isToday(start.timestamp)) return;
      if (await source.access() != LocationAccess.granted) return;
      final fix = await source.currentFix();
      if (fix == null) return;
      await _apply(entryId, fix);
    } catch (_) {
      // * A missing place is never worth an error.
    }
  }

  /// Fills a missing place on [entry] from the first of [imageNames] whose
  /// photo has GPS, when Save places is on. Call after the photos are saved.
  Future<void> fillFromPhotos(
    JournalModel entry,
    List<String> imageNames,
  ) async {
    try {
      final id = entry.id;
      if (!appData.value.saveLocation || id == null || hasPlace(entry)) return;
      final fix = await firstPhotoGps(imageNames);
      if (fix == null) return;
      await _apply(id, fix);
    } catch (_) {}
  }

  /// The one-time sweep behind "Find places from your photos": every kept
  /// entry (private ones too) with photos and no place takes the first
  /// photo location it finds; with lookups on, entries with coordinates but
  /// no name get one. Works whether or not Save places is on, because the
  /// writer asked for it. Never changes a place that is already set.
  ///
  /// Name lookups are spaced by [lookupGap] (iOS throttles them). When
  /// [isCancelled] turns true the sweep stops; what it saved stays.
  Future<BackfillResult> findPlacesFromPhotos({
    void Function(int done, int total)? onProgress,
    Duration lookupGap = const Duration(milliseconds: 1100),
    bool Function()? isCancelled,
  }) async {
    final lookups = appData.value.lookUpPlaceNames;
    final needPlace = <String>[];
    final needName = <String>[];
    for (final e in allJournalEntries.toList()) {
      final id = e.id;
      if (id == null || e.isDeleted || e.isClip || DraftEntries.isDraft(id)) {
        continue;
      }
      // * Not vault or waiting entries: their photos aren't plain on disk.
      if (e.privacyLevel != 0) continue;
      if (!hasPlace(e)) {
        if (e.images?.isNotEmpty ?? false) needPlace.add(id);
      } else if (lookups && (e.address?.trim().isEmpty ?? true)) {
        needName.add(id);
      }
    }
    final total = needPlace.length + needName.length;
    var done = 0, found = 0, named = 0;
    var looked = false;

    Future<String?> name(double lat, double lon) async {
      if (!lookups) return null;
      if (looked && lookupGap > Duration.zero) {
        await Future<void>.delayed(lookupGap);
      }
      looked = true;
      return nameFor(lat, lon);
    }

    bool stop() => isCancelled?.call() ?? false;
    for (final id in needPlace) {
      if (stop()) break;
      final e = findEntry(id);
      if (e != null && !e.isDeleted && !hasPlace(e)) {
        final fix = await firstPhotoGps(e.images ?? const []);
        if (fix != null) {
          final placeName = (e.address?.trim().isEmpty ?? true)
              ? await name(fix.lat, fix.lon)
              : null;
          final now = findEntry(id);
          if (now != null && !now.isDeleted && !hasPlace(now)) {
            now
              ..latitude = fix.lat
              ..longitude = fix.lon;
            if (placeName != null && (now.address?.trim().isEmpty ?? true)) {
              now.address = placeName;
            }
            await JournalEntriesController.instance.saveEntriesToLocalStorage(
              now,
            );
            found++;
          }
        }
      }
      onProgress?.call(++done, total);
    }

    for (final id in needName) {
      if (stop()) break;
      final e = findEntry(id);
      if (e != null && hasPlace(e) && (e.address?.trim().isEmpty ?? true)) {
        final placeName = await name(e.latitude!, e.longitude!);
        final now = findEntry(id);
        if (placeName != null &&
            now != null &&
            !now.isDeleted &&
            (now.address?.trim().isEmpty ?? true)) {
          now.address = placeName;
          await JournalEntriesController.instance.saveEntriesToLocalStorage(
            now,
          );
          named++;
        }
      }
      onProgress?.call(++done, total);
    }
    return BackfillResult(
      checked: needPlace.length,
      found: found,
      named: named,
    );
  }

  /// Writes [fix] (and its name, if lookups are on) to entry [id] unless it
  /// is gone or already has a place by then.
  Future<bool> _apply(String id, PlaceFix fix) async {
    final name = await nameFor(fix.lat, fix.lon);
    final e = findEntry(id);
    if (e == null || e.isDeleted || hasPlace(e)) return false;
    e
      ..latitude = fix.lat
      ..longitude = fix.lon;
    if (name != null && (e.address?.trim().isEmpty ?? true)) e.address = name;
    await JournalEntriesController.instance.saveEntriesToLocalStorage(e);
    return true;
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

/// What "Find places from your photos" did.
class BackfillResult {
  const BackfillResult({
    required this.checked,
    required this.found,
    required this.named,
  });

  /// Entries with photos and no place.
  final int checked;

  /// Of those, how many got a place from a photo.
  final int found;

  /// Entries that already had coordinates and got a name.
  final int named;
}

/// Whether [e] already has coordinates.
bool hasPlace(JournalModel e) => e.latitude != null && e.longitude != null;

bool _isToday(DateTime? t) {
  if (t == null) return false;
  final now = DateTime.now();
  return t.year == now.year && t.month == now.month && t.day == now.day;
}

/// EXIF sits at the start of a JPEG; reading this much is enough.
const _exifWindow = 256 * 1024;

/// GPS from the first stored photo in [imageNames] that has it.
Future<PlaceFix?> firstPhotoGps(List<String> imageNames) async {
  final dir = appData.value.directory;
  if (dir == null || dir.isEmpty) return null;
  for (final name in imageNames) {
    if (name.isEmpty) continue;
    final f = File('$dir/media/images/$name');
    try {
      if (!await f.exists()) continue;
      final raf = await f.open();
      try {
        final bytes = await raf.read(_exifWindow);
        final fix = photoGps(bytes);
        if (fix != null) return fix;
      } finally {
        await raf.close();
      }
    } catch (_) {}
  }
  return null;
}

final _houseNumber = RegExp(r'^\d+[a-zA-Z]?$');

/// Open Location Codes ("MRPF+FGJ"), which Android's geocoder gives as the
/// name of a spot with no named place.
final _plusCode = RegExp(
  r'^[23456789CFGHJMPQRVWX]{2,8}\+[23456789CFGHJMPQRVWX]*\b',
  caseSensitive: false,
);

/// "Westlands, Nairobi": the neighbourhood or named place, then the town.
String? formatPlaceName(Placemark p) {
  String? clean(String? s) {
    final t = s?.trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  final street = clean(p.street);
  var name = clean(p.name);
  // * Android often puts the house number or the street itself in `name`.
  if (name != null &&
      (_houseNumber.hasMatch(name) ||
          _plusCode.hasMatch(name) ||
          name == street)) {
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
