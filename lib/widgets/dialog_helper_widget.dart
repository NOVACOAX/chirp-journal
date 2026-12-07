import 'package:flutter/material.dart';
import 'package:get/get.dart';

/// The `DialogHelper` class provides methods for displaying `success` and `error` snack bars, as
/// well as showing and hiding `loading dialogs` in a Flutter application using the Get package.
class DialogHelper {
  /// This function displays a success snackbar with a title, body, and an icon indicating success.
  ///
  /// Args:
  ///   title (String): The `title` parameter is a String that represents the title of the success
  /// snackbar. It is displayed at the top of the snackbar and defaults to 'Success' if not provided.
  ///   body (String): The `body` parameter in the `successSnackBar` function is a string that
  /// represents the message or content to be displayed in the success snackbar. If no value is provided
  /// for the `body` parameter when calling the function, it will default to an empty string.
  ///   top (bool): The `top` parameter in the `successSnackBar` function is a boolean parameter that
  /// determines whether the snack bar should be displayed at the top or bottom of the screen. If `top`
  /// is set to `true`, the snack bar will be displayed at the top of the screen.
  /// Defaults to `true`
  static void successSnackBar({String? title, String? body, bool top = true}) {
    Get.snackbar(
      "Success",
      " ",
      snackPosition: top ? SnackPosition.TOP : SnackPosition.BOTTOM,
      titleText: Text(
        title ?? 'Success',
        style: const TextStyle(
          color: Colors.white70,
          fontWeight: FontWeight.w600,
        ),
      ),
      icon: Icon(Icons.check_circle, color: Colors.green[600]),
      backgroundColor: const Color.fromARGB(137, 56, 56, 56),
      duration: const Duration(seconds: 4),
      messageText: Text(
        body ?? ' ',
        style: TextStyle(color: Colors.green[600]),
      ),
    );
  }

  /// The `infoSnackBar` function displays a snack bar with an informational message, title, and icon at
  /// the specified position on the screen.
  ///
  /// Args:
  ///   title (String): The `title` parameter is a String that represents the title of the snackbar. It
  /// is displayed at the top of the snackbar and defaults to 'Info' if not provided.
  ///   body (String): The `body` parameter in the `infoSnackBar` function is used to specify the
  /// message or content that will be displayed in the snack bar. It is a string type parameter that
  /// represents the main text content of the snack bar. If no value is provided for the `body`
  /// parameter, a default
  ///   top (bool): The `top` parameter is a boolean value that determines whether the snack bar should
  /// be displayed at the top or bottom of the screen. If `top` is set to `true`, the snack bar will be
  /// displayed at the top; otherwise, it will be displayed at the bottom. Defaults to `true`
  static void infoSnackBar({String? title, String? body, bool top = true}) {
    Get.snackbar(
      "Info",
      " ",
      snackPosition: top ? SnackPosition.TOP : SnackPosition.BOTTOM,
      titleText: Text(
        title ?? 'Info',
        style: const TextStyle(
          color: Colors.white70,
          fontWeight: FontWeight.w600,
        ),
      ),
      icon: const Icon(Icons.check_circle, color: Colors.blue),
      backgroundColor: const Color.fromARGB(137, 56, 56, 56),
      duration: const Duration(seconds: 4),
      messageText: Text(
        body ?? ' ',
        style: const TextStyle(color: Colors.blue),
      ),
    );
  }

  /// The function `errorSnackBar` displays an error message as a snack bar with customizable title,
  /// body, and position.
  ///
  /// Args:
  ///   title (String): The `title` parameter is a String that represents the title of the error message
  /// to be displayed in the snackbar. It is optional and defaults to null if not provided.
  ///   body (String): The `body` parameter in the `errorSnackBar` function is used to specify the
  /// message or details of the error that occurred. If a value is provided for the `body` parameter
  /// when calling the `errorSnackBar` function, that value will be displayed as the error message in
  /// the snackbar.
  ///   top (bool): The `top` parameter in the `errorSnackBar` function is a boolean parameter that
  /// determines whether the snack bar should be displayed at the top or bottom of the screen. If `top`
  /// is set to `true`, the snack bar will be displayed at the top of the screen;
  /// Defaults to `true`
  static void errorSnackBar({String? title, String? body, bool top = true}) {
    Get.snackbar(
      "Error",
      "Something went wrong",
      snackPosition: top ? SnackPosition.TOP : SnackPosition.BOTTOM,
      titleText: Text(
        title ?? 'Error',
        style: const TextStyle(
          color: Colors.white70,
          fontWeight: FontWeight.w600,
        ),
      ),
      icon: Icon(Icons.error, color: Colors.red[700]),
      duration: const Duration(seconds: 4),
      backgroundColor: const Color.fromARGB(166, 56, 56, 56),
      messageText: Text(
        body ?? 'Something went wrong',
        style: TextStyle(color: Colors.red[600]),
      ),
    );
  }

  // * Show loading
  /// The `showLoading` function displays a loading dialog with an optional message in a Flutter
  /// application using the GetX package.
  ///
  /// Args:
  ///   message (String): The `message` parameter in the `showLoading` function is a nullable String
  /// that represents the text message to be displayed while showing the loading indicator. It provides
  /// information or feedback to the user about the ongoing loading process. If no message is provided,
  /// a default message "Loading..." will be displayed.
  ///   dismissible (bool): The `dismissible` parameter in the `showLoading` function is a boolean
  /// parameter that determines whether the loading dialog can be dismissed by tapping outside of it. If
  /// `dismissible` is set to `true`, the dialog can be dismissed by tapping outside of it. Defaults to false
  static int _openLoadingDialogs = 0;

  static void showLoading([String? message, bool dismissible = false]) {
    _openLoadingDialogs++;
    Get.dialog(
      barrierDismissible: dismissible,
      Dialog(
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const RepaintBoundary(
                child: CircularProgressIndicator.adaptive(),
              ),
              const SizedBox(height: 8),
              Text(
                message ?? 'Loading...',
                style: Get.textTheme.titleSmall?.copyWith(
                  color: Get.theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    ).whenComplete(() {
      // * Also covers a dismissible dialog closed by the user.
      if (_openLoadingDialogs > 0) _openLoadingDialogs--;
    });
  }

  // * Hide loading
  /// Closes a loading dialog opened by [showLoading]. Does nothing when none
  /// is open, so callers that hide twice (e.g. in both `catch` and `finally`)
  /// no longer pop an unrelated dialog or the current page.
  static void hideLoading() {
    if (_openLoadingDialogs <= 0) return;
    if (Get.isDialogOpen == true && Get.overlayContext != null) {
      Navigator.of(Get.overlayContext!).pop();
    }
  }

  /// Lists files that failed to back up or restore, each with its reason.
  static void showFileFailures({
    required String title,
    required String message,
    required List<({String name, String reason})> failures,
  }) {
    Get.dialog(
      AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: double.maxFinite,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: failures.length,
                  itemBuilder: (context, index) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.error_outline),
                    title: Text(
                      failures[index].name,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(failures[index].reason),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Get.back(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }
}
