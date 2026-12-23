import 'package:chirp_journal/services/drive_account.dart';
import 'package:flutter_test/flutter_test.dart';

/// Drive sign-in asks only for the Drive scopes. On iOS `requestScopes`
/// compares every requested scope with the granted ones as plain strings, and
/// Google grants `email` back as `.../auth/userinfo.email`, so asking for
/// `email` made Google ask again and then report Drive access as refused.
/// Both platforms ask for email by default.
void main() {
  test('Drive sign-in asks for the Drive scopes and nothing short-named', () {
    expect(googleSignIn.scopes, unorderedEquals(driveScopes));
    for (final scope in googleSignIn.scopes) {
      expect(scope, startsWith('https://'));
    }
  });
}
