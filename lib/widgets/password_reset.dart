import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/services/auth.dart';
import 'package:chirp_journal/widgets/form_fields.dart';

/// The `passwordReset` function displays a modal bottom sheet for resetting a user's password by
/// entering their email and sending a reset link.
///
/// Returns:
///   The `passwordReset` function is returning a modal bottom sheet widget that allows the user to
/// reset their password. When the "Send Reset Link" button is
/// pressed, it calls the `resetPassword` method from the `Auth` class.
void passwordReset() {
  showModalBottomSheet(
    context: Get.context!,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) {
      final TextEditingController resetEmailController =
          TextEditingController();
      return Padding(
        padding: EdgeInsets.only(
          left: 16.0,
          right: 16.0,
          top: 12.0,
          bottom: MediaQuery.of(context).viewInsets.bottom + 12.0,
        ),
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            spacing: 24.0,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Password Reset',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              emailFormField(controller: resetEmailController, label: 'Email'),
              Row(
                spacing: 8.0,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () {
                      Navigator.of(Get.overlayContext!).pop();
                    },
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () {
                      Auth().resetPassword(email: resetEmailController.text);
                      Navigator.of(Get.overlayContext!).pop();
                    },
                    child: const Text('Send Reset Link'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}
