import 'dart:async';

import 'package:chirp_journal/services/places.dart';
import 'package:geocoding/geocoding.dart';

/// A [LocationSource] that answers from fields, and counts its calls.
class FakeLocationSource implements LocationSource {
  FakeLocationSource({
    this.accessResult = LocationAccess.granted,
    LocationAccess? requestResult,
    this.fix,
    this.placemarkResult,
    this.placemarkThrows = false,
  }) : requestResult = requestResult ?? accessResult;

  LocationAccess accessResult;
  LocationAccess requestResult;
  PlaceFix? fix;
  Placemark? placemarkResult;
  bool placemarkThrows;

  /// When set, [currentFix] waits for it before answering.
  Completer<void>? fixGate;

  int requestCalls = 0;
  int fixCalls = 0;
  int placemarkCalls = 0;

  @override
  Future<LocationAccess> access() async => accessResult;

  @override
  Future<LocationAccess> request() async {
    requestCalls++;
    return accessResult = requestResult;
  }

  @override
  Future<PlaceFix?> currentFix({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    fixCalls++;
    await fixGate?.future;
    return fix;
  }

  @override
  Future<Placemark?> placemark(double lat, double lon) async {
    placemarkCalls++;
    if (placemarkThrows) throw StateError('no network');
    return placemarkResult;
  }
}
