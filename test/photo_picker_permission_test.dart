import 'dart:io';

import 'package:chirp_journal/services/external_activity.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:client_information/client_information.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:permission_handler/permission_handler.dart';

class _FakePicker extends ImagePickerPlatform {
  @override
  Future<List<XFile>> getMultiImageWithOptions({
    MultiImagePickerOptions options = const MultiImagePickerOptions(),
  }) async => [XFile('/a.jpg'), XFile('/b.jpg')];

  @override
  Future<XFile?> getVideo({
    required ImageSource source,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    Duration? maxDuration,
  }) async => XFile('/c.mp4');
}

/// Google Play doesn't allow READ_MEDIA_IMAGES and READ_MEDIA_VIDEO for an app
/// that can use the system photo picker.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter.baseflow.com/permissions/methods');

  test('the Android manifest asks for no photo or video access', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifest, isNot(contains('READ_MEDIA_IMAGES')));
    expect(manifest, isNot(contains('READ_MEDIA_VIDEO')));
    expect(manifest, isNot(contains('READ_MEDIA_VISUAL_USER_SELECTED')));
  });

  // * Off iOS the app takes the Android path, so this covers it on any host.
  testWidgets('photos and videos are picked without asking for permission', (
    tester,
  ) async {
    final asked = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      asked.add(call.method);
      return call.method == 'checkPermissionStatus'
          ? PermissionStatus.denied.index
          : <int, int>{};
    });
    final realPicker = ImagePickerPlatform.instance;
    final realInformation = clientInformation;
    ImagePickerPlatform.instance = _FakePicker();
    ClientInformation.mockOn(osVersion: '16');
    clientInformation = await ClientInformation.fetch();
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
      ImagePickerPlatform.instance = realPicker;
      ClientInformation.mockOff();
      clientInformation = realInformation;
      ExternalActivity.reset();
    });
    await tester.pumpWidget(const GetMaterialApp(home: Scaffold()));

    Future<List<String>> pick(FileSelectType type) async {
      final files = AppFunctions().selectFiles(type: type);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      return [for (final file in await files) file!.path];
    }

    expect(await pick(FileSelectType.image), ['/a.jpg', '/b.jpg']);
    expect(await pick(FileSelectType.video), ['/c.mp4']);
    expect(asked, isEmpty);
  });
}
