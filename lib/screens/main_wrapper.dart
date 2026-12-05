import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:chirp_journal/screens/auth/welcome.dart';
import 'package:chirp_journal/screens/top_level_wrapper.dart';

/// The `MainWrapper` class in Dart uses a StreamBuilder to conditionally display either the
/// `TopLevelWrapper` or Welcome widget based on the user's authentication state.
class MainWrapper extends StatelessWidget {
  const MainWrapper({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snapshot) {
          if (snapshot.hasData) {
            return const TopLevelWrapper();
          } else {
            return const Welcome();
          }
        },
      ),
    );
  }
}
