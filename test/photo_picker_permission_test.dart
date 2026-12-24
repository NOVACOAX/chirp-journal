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
  Future<List<XFile>> getMedia({required MediaOptions options}) async {
    expect(options.allowMultiple, isTrue);
    expect(options.limit, isNull);
    return [XFile('/a.jpg'), XFile('/c.mp4')];
  }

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

  // * No platform branch: on iOS a declined Apple Music prompt
  // * (`Permission.mediaLibrary`) used to block every pick.
  // * iPhones report "iOS 26.4"; parsing that as an int threw before the
  // * picker opened, so nothing happened when adding a photo.
  for (final osVersion in ['16', 'iOS 26.4', '8.1.0']) {
    testWidgets('photos and videos are picked without asking for permission '
        '(osVersion $osVersion)', (tester) async {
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
      clientInformation = ClientInformation()..osVersion = osVersion;
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          channel,
          null,
        );
        ImagePickerPlatform.instance = realPicker;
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
      expect(await pick(FileSelectType.media), ['/a.jpg', '/c.mp4']);
      expect(asked, isEmpty);
    });
  }
}
