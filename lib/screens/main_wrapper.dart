import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/services/controllers.dart';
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
            // * UserController opens the user's journal box, registers
            // * JournalEntriesController, then navigates to the wrapper.
            // * Showing TopLevelWrapper before that raced the box opening.
            if (Get.isRegistered<JournalEntriesController>()) {
              return const TopLevelWrapper();
            }
            return const Center(child: CircularProgressIndicator.adaptive());
          } else {
            return const Welcome();
          }
        },
      ),
    );
  }
}
