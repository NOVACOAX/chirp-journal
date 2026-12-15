import 'package:flutter/services.dart';

/// What the phone offers the on-device AI (`chirp/device`).
class DeviceInfo {
  const DeviceInfo({
    required this.ramBytes,
    required this.arm64,
    required this.freeBytes,
    required this.cactusOk,
  });

  final int ramBytes;

  /// 64-bit ARM with dot product instructions.
  final bool arm64;
  final int freeBytes;

  /// The Cactus engine (Whistle, Mirage) can run: not on iOS before 27.2.
  final bool cactusOk;

  static const unknown = DeviceInfo(
    ramBytes: 0,
    arm64: false,
    freeBytes: 0,
    cactusOk: false,
  );
}

const _channel = MethodChannel('chirp/device');

/// The phone's [DeviceInfo]; [DeviceInfo.unknown] (nothing runs) if the
/// channel fails. Tests replace this.
Future<DeviceInfo> Function() readDeviceInfo = () async {
  try {
    final m = await _channel.invokeMapMethod<String, Object?>('info');
    if (m == null) return DeviceInfo.unknown;
    return DeviceInfo(
      ramBytes: (m['ram'] as num?)?.toInt() ?? 0,
      arm64: m['arm64'] == true,
      freeBytes: (m['free'] as num?)?.toInt() ?? 0,
      cactusOk: m['cactusOk'] == true,
    );
  } on PlatformException {
    return DeviceInfo.unknown;
  } on MissingPluginException {
    return DeviceInfo.unknown;
  }
};

/// On Wi-Fi or another unmetered connection. False when unsure.
Future<bool> Function() onUnmeteredNetwork = () async {
  try {
    return await _channel.invokeMethod<bool>('unmetered') ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
};

/// Low battery or power saving: background AI work waits.
Future<bool> Function() batteryLow = () async {
  try {
    return await _channel.invokeMethod<bool>('batteryLow') ?? false;
  } on PlatformException {
    return false;
  } on MissingPluginException {
    return false;
  }
};
