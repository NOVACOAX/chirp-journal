import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/screens/auth/welcome.dart';
import 'package:chirp_journal/screens/top_level_wrapper.dart';

/// The `MainWrapper` class in Dart follows the signed-in account to display either the
/// `TopLevelWrapper` or Welcome widget based on the user's authentication state.
class MainWrapper extends StatelessWidget {
  const MainWrapper({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Obx(() {
        if (AccountService.instance.account.value != null) {
          // * UserController opens the user's journal box, registers
          // * JournalEntriesController, then navigates to the wrapper.
          // * Showing TopLevelWrapper before that raced the box opening.
          if (Get.isRegistered<JournalEntriesController>()) {
            return const TopLevelWrapper();
          }
          return const Center(child: CircularProgressIndicator.adaptive());
        }
        return const Welcome();
      }),
    );
  }
}
