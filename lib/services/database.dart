import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:chirp_journal/models/user_model.dart';
import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/services/auth.dart';
import 'package:chirp_journal/services/profile_save.dart';
import 'package:chirp_journal/shared/variables.dart';
// import 'package:path/path.dart' as path;

/// The `Database` class in Dart provides methods for creating, updating, and retrieving user
/// information, setting FCM tokens, and sending feedback with error handling.
class Database {
  final FirebaseFirestore firestore = FirebaseFirestore.instance;

  Database() {
    _configureFirestore();
  }

  void _configureFirestore() {
    if (kIsWeb) {
      // * Web configuration
    } else {
      // * Android and iOS
      firestore.settings = const Settings(persistenceEnabled: true);
    }
  }

  final _usersRef = FirebaseFirestore.instance.collection('users');

  /// The function `createNewUser` creates a new user in a Firestore database and returns a boolean
  /// indicating success or failure.
  ///
  /// Args:
  ///   user (UserModel): The `createNewUser` function takes an optional `UserModel` object as a
  /// parameter. This object represents the user data that will be used to create a new user in the
  /// Firestore database.
  ///
  /// Returns:
  ///   The `createNewUser` function returns a `Future<bool>`. If the user creation is successful, it
  /// returns `true`. If there is an error during the process (specifically a `FirebaseFirestore`
  /// error), it returns `false`.
  Future<bool> createNewUser(UserModel? user) async {
    try {
      await _usersRef.doc(user?.id).set({
        "userName": user?.userName,
        "email": user?.email,
        "role": user?.role,
        "displayPicture": user?.displayPicture,
      });
      return true;
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        print('Failed to create new user : $e');
      }
      return false;
    }
  }

  /// The updateUser function updates user information in a Firestore database and authenticates the
  /// user if necessary.
  ///
  /// Args:
  ///   user (UserModel): The `user` parameter in the `updateUser` function is of type `UserModel` and
  /// is required. It represents the user object that you want to update with the new information.
  ///
  ///   currentPassword (String): The `currentPassword` parameter in the `updateUser` function is used
  /// to provide the current password of the user for authentication purposes when updating user
  /// information. It is typically required when a user wants to change sensitive information like their
  /// email address or password.
  ///
  ///   newPassword (String): The `newPassword` parameter in the `updateUser` function is used to
  /// specify the new password that the user wants to set for their account. If the `newPassword` is
  /// provided and is not empty, it will be used to update the user's password during the update
  /// process.
  ///
  /// Returns:
  ///   The `updateUser` function returns a `Future<bool>`. It returns `true` if the user information
  /// was successfully updated, and `false` if there was an error or if the user ID does not match the
  /// current user's ID.
  Future<bool> updateUser({
    required UserModel user,
    String? currentPassword,
    String? newPassword,
  }) async {
    if (user.id != userData.value.id) {
      DialogHelper.errorSnackBar(body: 'Sign in again first.');
      return false;
    }
    if (AccountService.instance.isServer) {
      return _updateServerUser(user, currentPassword, newPassword);
    }
    final signInChanged =
        (newPassword != null && newPassword.isNotEmpty) ||
        userData.value.userName != user.userName ||
        userData.value.email != user.email ||
        userData.value.displayPicture != user.displayPicture;
    final error = await saveProfile(
      updateSignIn: signInChanged
          ? () => Auth().updateUser(
              username: user.userName,
              email: user.email,
              displayPicture: user.displayPicture,
              currentPassword: currentPassword,
              newPassword: newPassword,
            )
          : null,
      updateProfile: () => _usersRef.doc(user.id).update({
        "userName": user.userName,
        "email": user.email,
        "displayPicture": user.displayPicture,
        "driveBackup": user.driveBackup,
        "backupMedia": user.backupMedia,
        // "lastDriveBackup": user.lastDriveBackup,
      }),
    );
    if (error != null) DialogHelper.errorSnackBar(body: error);
    return error == null;
  }

  /// A server account keeps its profile on the server. Its email is its
  /// username there, so it can't change.
  Future<bool> _updateServerUser(
    UserModel user,
    String? currentPassword,
    String? newPassword,
  ) async {
    final accounts = AccountService.instance;
    try {
      if (user.email != null &&
          user.email!.trim().toLowerCase() !=
              (userData.value.email ?? '').toLowerCase()) {
        throw AccountException(
          "An account on your own server can't change its email.",
        );
      }
      if (newPassword != null && newPassword.isNotEmpty) {
        await accounts.changeServerPassword(currentPassword ?? '', newPassword);
      }
      await accounts.updateServerProfile(
        userName: user.userName,
        driveBackup: user.driveBackup,
        backupMedia: user.backupMedia,
      );
      return true;
    } on AccountException catch (e) {
      DialogHelper.errorSnackBar(top: true, body: e.message);
      return false;
    }
  }

  /// This Dart function retrieves a user document from a Firestore database based on the provided user
  /// ID.
  ///
  /// Args:
  ///   uid (String): The `uid` parameter in the `getUser` function is a String that represents the
  /// unique identifier of a user. It is used to fetch the user data from a Firestore document with the
  /// corresponding identifier.
  ///
  /// Returns:
  ///   The `getUser` function returns a `Future<UserModel?>`. This means that it is a future that will
  /// eventually resolve to either a `UserModel` object or `null`.
  Future<UserModel?> getUser(String? uid) async {
    try {
      DocumentSnapshot doc = await _usersRef.doc(uid).get();
      if (doc.exists) {
        return UserModel.fromDocumentSnapshot(doc: doc);
      }
    } catch (e) {
      if (kDebugMode) {
        print('Failed to get user : $e');
      }
    }
    return null;
  }

  /// The function `fcmToken` updates the FCM token for a user in Firestore and returns true if
  /// successful, false otherwise.
  ///
  /// Args:
  ///   userId (String): The `userId` parameter is a required `String` that represents the unique
  /// identifier of the user for whom the FCM token is being updated in the Firestore database.
  ///
  ///   token (String): The `token` parameter in the `fcmToken` function represents the FCM (Firebase
  /// Cloud Messaging) token that is used to identify the device for push notifications. This token is
  /// unique to each device and is required for sending push notifications to that specific device.
  ///
  /// Returns:
  ///   The function `fcmToken` returns a `Future<bool>`. It returns `true` if setting the FCM token for
  /// the specified user is successful, and `false` if there is an error during the process.
  Future<bool> fcmToken({required String userId, required String token}) async {
    try {
      await firestore.collection('users').doc(userId).update({
        'FCMToken': token,
      });
      return true;
    } catch (e) {
      if (kDebugMode) {
        print('Failed to set FCM token : $e');
      }
    }
    return false;
  }

  /// The function `sendFeedback` uploads images and user feedback to Firestore and returns a boolean
  /// indicating success or failure.
  ///
  /// Args:
  ///   feedback (String): The `feedback` parameter is a required String that represents the feedback
  /// message provided by the user.
  ///
  ///   images (List<File>): The `images` parameter in the `sendFeedback` function is a list of `File`
  /// objects. These `File` objects represent the images that the user wants to attach as part of their
  /// feedback.
  ///
  ///   rating (String): The `rating` parameter in the `sendFeedback` function is a required String that
  /// represents the rating given for the feedback. It is used to store the rating information along
  /// with other details like feedback text, images, and user ID in a Firestore document.
  ///
  /// Returns:
  ///   The `sendFeedback` function returns a `Future<bool>`. It returns `true` if the feedback
  /// submission is successful, and `false` if there is an error while sending the feedback to the
  /// Firestore database.
  Future<bool> sendFeedback({
    required String feedback,
    required int rating,
  }) async {
    String? userId = userData.value.id;
    // * Feedback goes to Chirp's Firestore, which only takes it from
    // * signed-in Chirp accounts.
    if (AccountService.instance.isServer) return false;
    try {
      // List<String> links = [];

      // for (File image in images) {
      //   String? docURL = await Storage().uploadFile(
      //       name:
      //           '${Timestamp.now().microsecondsSinceEpoch}${path.extension(image.path.toString())}',
      //       file: image,
      //       location: 'feedback');
      //   if (docURL != null) {
      //     links.add(docURL);
      //   }
      // }

      var docRef = firestore.collection('feedback').doc();
      await docRef.set({
        'reportingUserID': userId,
        'rating': rating,
        'feedback': feedback,
        // 'images': links,
        'status': 'received',
        'timestamp': Timestamp.now(),
      });

      return true;
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        print('Failed to send feedback : $e');
      }
      return false;
    }
  }
}
