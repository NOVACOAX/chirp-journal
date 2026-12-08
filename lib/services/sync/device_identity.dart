import 'dart:convert';

import 'package:crypto/crypto.dart';

/// Which app install this is, for sync and server sign-ins.
///
/// [platformId] is the platform's id for this app on this phone (Android's
/// ANDROID_ID, which differs per signing key; on iOS a Keychain id that
/// outlives a reinstall). [appId] is the package name, which ends in
/// `.debug` for the debug app. The id stays the same when the app is
/// reinstalled, and the debug app and the store app get different ones.
/// It is hashed, so the server never sees the platform id. Null when the
/// platform gave no usable id.
String? installDeviceId({required String? platformId, required String? appId}) {
  bool usable(String? s) =>
      s != null && s.isNotEmpty && !s.startsWith('unknown');
  if (!usable(platformId) || !usable(appId)) return null;
  return sha256
      .convert(utf8.encode('chirp-journal/device:$appId:$platformId'))
      .toString()
      .substring(0, 32);
}

/// Whether this is a debug build or the debug app (installed next to the
/// store app under a package name ending in `.debug`).
bool isDebugApp({required bool debugBuild, required String? appId}) =>
    debugBuild || (appId?.endsWith('.debug') ?? false);

/// The name other devices see for this one.
String deviceLabel(String name, {required bool debug}) =>
    debug ? '$name (debug)' : name;
