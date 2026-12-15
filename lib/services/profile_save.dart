import 'package:chirp_journal/services/account.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

/// How the writer proves who they are before their password or email
/// changes.
enum SignInProof { password, google }

/// The proof to ask Firebase for. An empty [currentPassword] means the
/// writer left the old password out, so a linked Google account is used.
SignInProof signInProof({
  required bool hasPassword,
  required bool hasGoogle,
  String? currentPassword,
}) {
  if (hasPassword && (currentPassword ?? '').isNotEmpty) {
    return SignInProof.password;
  }
  if (hasGoogle) return SignInProof.google;
  throw AccountException('Enter your old password first.');
}

/// Runs [updateSignIn] (email, password), then [updateProfile]. Returns
/// null when everything was saved, or what to tell the writer. When the
/// sign-in change is refused, the profile isn't touched.
Future<String?> saveProfile({
  Future<void> Function()? updateSignIn,
  required Future<void> Function() updateProfile,
}) async {
  try {
    await updateSignIn?.call();
    await updateProfile();
    return null;
  } on AccountException catch (e) {
    return e.message;
  } on FirebaseException catch (e) {
    if (kDebugMode) print('Failed to save the profile: $e');
    return switch (e.code) {
      'invalid-credential' ||
      'wrong-password' => "That's not your old password. Nothing was changed.",
      'too-many-requests' => 'Too many tries. Wait a few minutes.',
      'network-request-failed' =>
        "Couldn't reach Chirp. Check your connection and try again.",
      _ => e.message ?? 'Could not save your changes.',
    };
  }
}
