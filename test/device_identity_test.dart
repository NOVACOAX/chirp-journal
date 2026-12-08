import 'package:chirp_journal/services/sync/device_identity.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('installDeviceId', () {
    const androidId = '9f3c2a1b4d5e6f70';

    test('is the same every time for one install', () {
      final id = installDeviceId(
        platformId: androidId,
        appId: 'com.magpiethebrand.journal',
      );
      expect(id, hasLength(32));
      expect(id, matches(RegExp(r'^[0-9a-f]+$')));
      expect(
        installDeviceId(
          platformId: androidId,
          appId: 'com.magpiethebrand.journal',
        ),
        id,
      );
    });

    test('differs for the debug app on the same phone', () {
      expect(
        installDeviceId(
          platformId: androidId,
          appId: 'com.magpiethebrand.journal.debug',
        ),
        isNot(
          installDeviceId(
            platformId: androidId,
            appId: 'com.magpiethebrand.journal',
          ),
        ),
      );
    });

    test('does not contain the platform id', () {
      final id = installDeviceId(platformId: androidId, appId: 'app')!;
      expect(id.contains(androidId), isFalse);
    });

    test('is null without a usable platform id', () {
      for (final platformId in [null, '', 'unknown_device_id']) {
        expect(installDeviceId(platformId: platformId, appId: 'app'), isNull);
      }
      expect(installDeviceId(platformId: androidId, appId: null), isNull);
    });
  });

  test('the debug app is labelled', () {
    bool debug(String appId) => isDebugApp(debugBuild: false, appId: appId);

    expect(debug('com.magpiethebrand.journal.debug'), isTrue);
    expect(debug('com.magpiethebrand.journal'), isFalse);
    expect(
      isDebugApp(debugBuild: true, appId: 'com.magpiethebrand.journal'),
      isTrue,
    );
    expect(deviceLabel('Pixel 8', debug: true), 'Pixel 8 (debug)');
    expect(deviceLabel('Pixel 8', debug: false), 'Pixel 8');
  });
}
