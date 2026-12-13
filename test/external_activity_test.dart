import 'dart:async';

import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter.baseflow.com/permissions/methods');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    ExternalActivity.reset();
  });

  test('a permission dialog counts as a screen outside the app', () async {
    final answered = Completer<void>();
    bool? outsideWhileAsking;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          switch (call.method) {
            case 'checkPermissionStatus':
              return PermissionStatus.denied.index;
            case 'requestPermissions':
              outsideWhileAsking = ExternalActivity.active;
              await answered.future;
              final asked = (call.arguments as List).cast<int>();
              return {for (final p in asked) p: PermissionStatus.granted.index};
          }
          return null;
        });
    final result = AppFunctions().requestPermission(
      permissions: [Permission.camera],
      showDialog: false,
    );
    await pumpEventQueue();
    expect(outsideWhileAsking, isTrue);
    answered.complete();
    expect(await result, isTrue);
    expect(ExternalActivity.active, isFalse);
  });
}
