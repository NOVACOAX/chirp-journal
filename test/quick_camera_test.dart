import 'package:chirp_journal/services/quick_camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

class _StockCamera extends ImagePickerPlatform {
  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => XFile('/stock.jpg');

  @override
  Future<XFile?> getVideo({
    required ImageSource source,
    CameraDevice preferredCameraDevice = CameraDevice.rear,
    Duration? maxDuration,
  }) async => XFile('/stock.mp4');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('chirp/camera');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late ImagePickerPlatform real;

  setUp(() {
    real = ImagePickerPlatform.instance;
    ImagePickerPlatform.instance = _StockCamera();
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  });

  tearDown(() {
    ImagePickerPlatform.instance = real;
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  test('an iPhone uses the camera with no confirm step', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return '/${call.method}';
    });
    expect((await QuickCamera.photo())?.path, '/photo');
    expect(
      (await QuickCamera.video(maxDuration: const Duration(seconds: 10)))?.path,
      '/video',
    );
    expect(calls.last.arguments, {'maxSeconds': 10});
  });

  test('cancelling does not open the stock camera', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => null);
    expect(await QuickCamera.photo(), isNull);
  });

  test('without the channel, or on Android, the stock camera opens', () async {
    expect((await QuickCamera.photo())?.path, '/stock.jpg');
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    messenger.setMockMethodCallHandler(channel, (_) async => '/wrong');
    expect((await QuickCamera.photo())?.path, '/stock.jpg');
  });
}
