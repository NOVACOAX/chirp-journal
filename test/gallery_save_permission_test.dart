import 'package:chirp_journal/services/functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:permission_handler/permission_handler.dart';

/// Saving a photo or video to the phone's gallery asks only for what writing
/// needs. On iOS `Permission.mediaLibrary` is Apple Music access, so declining
/// that prompt used to stop every save.
void main() {
  test('iOS asks to add photos, never for Apple Music', () {
    expect(galleryPermissions(ios: true, androidVersion: 0), [
      Permission.photosAddOnly,
    ]);
  });

  test('Android before 13 asks for storage', () {
    expect(galleryPermissions(ios: false, androidVersion: 12), [
      Permission.storage,
    ]);
  });

  test('Android 13 and later asks for nothing', () {
    expect(galleryPermissions(ios: false, androidVersion: 14), isEmpty);
  });
}
