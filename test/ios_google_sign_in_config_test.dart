import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Google Sign-In on iOS returns to the app through the reversed client ID as
/// a URL scheme. Without it in Info.plist the SDK throws inside `signIn` and
/// the app crashes: Sync now with Drive and Sign in with Google both did.
void main() {
  test('Info.plist registers the reversed client ID as a URL scheme', () {
    final googleService = File(
      'ios/Runner/GoogleService-Info.plist',
    ).readAsStringSync();
    final reversed = RegExp(
      r'<key>REVERSED_CLIENT_ID</key>\s*<string>([^<]+)</string>',
    ).firstMatch(googleService)!.group(1)!;

    final info = File('ios/Runner/Info.plist').readAsStringSync();
    final urlTypes = RegExp(
      r'<key>CFBundleURLTypes</key>\s*<array>([\s\S]*?)</array>\s*<key>',
    ).firstMatch(info)?.group(1);

    expect(urlTypes, isNotNull, reason: 'Info.plist has no CFBundleURLTypes');
    expect(urlTypes, contains('<string>$reversed</string>'));
  });
}
