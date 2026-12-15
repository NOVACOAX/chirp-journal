import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/services/profile_save.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('signInProof', () {
    test('uses the old password when it was typed', () {
      expect(
        signInProof(hasPassword: true, hasGoogle: true, currentPassword: 'old'),
        SignInProof.password,
      );
    });

    test('uses Google when the old password was left empty', () {
      expect(
        signInProof(hasPassword: true, hasGoogle: true, currentPassword: ''),
        SignInProof.google,
      );
    });

    test('uses Google for an account without a password', () {
      expect(
        signInProof(hasPassword: false, hasGoogle: true),
        SignInProof.google,
      );
    });

    test('asks for the old password when there is no Google sign-in', () {
      expect(
        () => signInProof(
          hasPassword: true,
          hasGoogle: false,
          currentPassword: '',
        ),
        throwsA(isA<AccountException>()),
      );
    });
  });

  group('saveProfile', () {
    test('saves the profile after the sign-in change', () async {
      final steps = <String>[];
      final error = await saveProfile(
        updateSignIn: () async => steps.add('sign-in'),
        updateProfile: () async => steps.add('profile'),
      );
      expect(error, isNull);
      expect(steps, ['sign-in', 'profile']);
    });

    test('a refused old password is an error, and saves nothing', () async {
      for (final code in ['invalid-credential', 'wrong-password']) {
        var saved = false;
        final error = await saveProfile(
          updateSignIn: () async => throw FirebaseAuthException(code: code),
          updateProfile: () async => saved = true,
        );
        expect(error, contains('old password'), reason: code);
        expect(saved, isFalse, reason: code);
      }
    });

    test('passes on a message meant for the writer', () async {
      final error = await saveProfile(
        updateSignIn: () async => throw AccountException('Pick another.'),
        updateProfile: () async {},
      );
      expect(error, 'Pick another.');
    });

    test('a profile that could not be saved is an error', () async {
      final error = await saveProfile(
        updateProfile: () async => throw FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Nope.',
        ),
      );
      expect(error, 'Nope.');
    });
  });
}
