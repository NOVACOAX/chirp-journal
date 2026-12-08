import 'dart:async';
import 'dart:io';
import 'package:chirp_journal/config/firebase_options.dart';
import 'package:chirp_journal/models/app_data_model.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:email_validator/email_validator.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:chirp_journal/models/user_model.dart';
import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/widgets/new_google_user_widget.dart';
import 'package:path/path.dart' as path;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/database.dart';
import 'package:chirp_journal/services/storage.dart';

/// The `Auth` class in Dart provides methods for user authentication, registration, password reset, and
/// updating user information using Firebase services.
class Auth {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFunctions _functions = FirebaseFunctions.instanceFor(
    region: 'europe-west1',
  );

  /// The function `registerWithEmailAndPassword` registers a new user with email, password, username,
  /// and optional image file, handling authentication, user creation, and error messages.
  ///
  /// Args:
  ///
  ///   email (String): The `email` parameter is a required `String` that represents the email address
  /// of the user who is registering for an account.
  ///
  ///   password (String): The `password` parameter in the `registerWithEmailAndPassword` function is a
  /// required parameter of type String. It is used to store the password provided by the user for
  /// creating a new account.
  ///
  ///   userName (String): The `userName` parameter in the `registerWithEmailAndPassword` function is a
  /// required parameter of type `String`. It represents the username that the user wants to use for
  /// their account registration. This username will be associated with the user's account details in
  /// the database.
  ///
  ///   imageFile (File): The `imageFile` parameter in the `registerWithEmailAndPassword` function is an
  /// optional parameter of type `File`. It is used to provide an image file that can be uploaded as the
  /// user's display picture during the registration process.
  ///
  /// Returns:
  ///   The `registerWithEmailAndPassword` function returns a `Future` that resolves to a boolean value.
  /// It returns `true` if the user registration process is successful, and `false` if there is an error
  /// during the registration process.
  Future registerWithEmailAndPassword({
    required String email,
    required String password,
    required String userName,
    File? imageFile,
  }) async {
    try {
      DialogHelper.showLoading('Loading ...');
      UserCredential result = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password.trim(),
      );
      User? user = result.user;
      if (user?.uid != null) {
        // * Create new doc from user
        var newUserModel = UserModel();
        newUserModel.id = user?.uid;
        newUserModel.email = user?.email;
        newUserModel.userName = userName.trim();
        // * Upload display picture
        if (imageFile != null) {
          String? imageURL = await Storage().uploadDP(
            name: '${user?.uid}${path.extension(imageFile.path.toString())}',
            image: imageFile,
          );
          newUserModel.displayPicture = imageURL;
        }

        Database().createNewUser(newUserModel);
        Analytics.userSignup(signUpMethod: SignupMethod.emailAndPassword);
      }
      DialogHelper.hideLoading();
      return true;
    } on FirebaseAuthException catch (e) {
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(
        title: 'Account creation failed',
        body: e.message.toString(),
        top: false,
      );
      return false;
    }
  }

  /// The function `loginWithEmailAndPassword` attempts to log in a user with provided email and
  /// password, showing loading dialog and error message if authentication fails.
  ///
  /// Args:
  ///
  ///   email (String): The `email` parameter is a required `String` that represents the email address
  /// entered by the user for logging in.
  ///
  ///   password (String): The `password` parameter in the `loginWithEmailAndPassword` function is a
  /// required parameter of type `String`. It is used to store the password provided by the user for
  /// logging in.
  ///
  /// Returns:
  ///   The `loginWithEmailAndPassword` function returns a `Future<bool>`. It returns `true` if the user
  /// is successfully logged in with the provided email and password, and `false` if there is an error
  /// during the login process.
  Future<bool> loginWithEmailAndPassword({
    required String email,
    required String password,
  }) async {
    try {
      DialogHelper.showLoading('Loading ...');
      final result = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password.trim(),
      );
      DialogHelper.hideLoading();
      // * Firebase has the final say on the password: if it changed (or was
      // * reset by email), bring the linked server along.
      final uid = result.user?.uid;
      if (uid != null) {
        unawaited(
          AccountService.instance.chirpSignedInWithPassword(
            uid,
            email,
            password.trim(),
          ),
        );
      }
      Analytics.userLogin(loginMethod: LoginMethod.emailAndPassword);
      return true;
    } on FirebaseAuthException catch (e) {
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(
        title: 'Registration Failed',
        body: e.message.toString(),
        top: false,
      );
      return false;
    }
  }

  /// Name of the secondary Firebase app used by [_googleProfileExists].
  static const _profileProbeAppName = 'googleProfileProbe';

  /// Whether the Google account behind [credential] already has a profile
  /// doc, i.e. whether this is a sign-in or a new registration.
  ///
  /// The credential is signed into a separate, short-lived Firebase app and
  /// the user's own `users/{uid}` doc is read there. The main app's auth
  /// state doesn't change, so the auth listener in `UserController` doesn't
  /// navigate into the app before a new user has finished signing up, and
  /// the security rules don't have to let anyone search `users` by email.
  Future<bool> _googleProfileExists(AuthCredential credential) async {
    FirebaseApp probe;
    try {
      probe = Firebase.app(_profileProbeAppName);
    } on FirebaseException {
      probe = await Firebase.initializeApp(
        name: _profileProbeAppName,
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    final probeAuth = FirebaseAuth.instanceFor(app: probe);
    try {
      final result = await probeAuth.signInWithCredential(credential);
      // * Server only: an empty offline cache must not look like "new user".
      final doc = await FirebaseFirestore.instanceFor(app: probe)
          .collection('users')
          .doc(result.user!.uid)
          .get(const GetOptions(source: Source.server));
      return doc.exists;
    } finally {
      await probeAuth.signOut();
    }
  }

  /// Starts Google sign-in, then either signs in an existing user or shows
  /// the sheet that finishes registering a new one.
  ///
  /// Returns `true` only if an existing user was signed in.
  Future<bool> googleUser() async {
    try {
      DialogHelper.showLoading('Loading ...');
      await GoogleSignIn().signOut();
      final GoogleSignInAccount? gUser = await GoogleSignIn.standard(
        scopes: [
          'profile',
          'email',
          'https://www.googleapis.com/auth/drive.file',
          'https://www.googleapis.com/auth/drive.appdata',
        ],
      ).signIn();
      if (gUser == null) {
        DialogHelper.hideLoading();
        return false;
      }
      final GoogleSignInAuthentication gAuth = await gUser.authentication;
      final registered = await _googleProfileExists(
        GoogleAuthProvider.credential(
          accessToken: gAuth.accessToken,
          idToken: gAuth.idToken,
        ),
      );
      DialogHelper.hideLoading();
      if (registered) {
        return signInWithGoogle(gUser: gUser);
      }
      showNewGoogleUserWidget(gUser: gUser);
      return false;
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        print('Error authenticating Google user: $e');
      }
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(
        title: 'Login Failed',
        body: e.code == 'unavailable'
            ? "Couldn't reach the server. Check your connection and try again."
            : e.message ?? 'Something went wrong while trying to Log you in.',
        top: false,
      );
      return false;
    } catch (e) {
      if (kDebugMode) {
        print('Error authenticating Google user: ${e.toString()}');
      }
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(
        title: 'Login Failed',
        body: 'Something went wrong while trying to Log you in.',
        top: false,
      );
      return false;
    }
  }

  /// The function `registerWithGoogle` handles user registration with Google authentication, including
  /// updating user information and uploading a display picture.
  ///
  /// Args:
  ///   gUser (GoogleSignInAccount): The `gUser` parameter is of type `GoogleSignInAccount` and is
  /// required for the function `registerWithGoogle`. It represents the Google sign-in account of the
  /// user who is trying to register with your application using Google authentication.
  ///   imageFile (File): The `imageFile` parameter in the `registerWithGoogle` function is a File
  /// object that represents an image file. It is an optional parameter, meaning it can be null if no
  /// image file is provided during the registration process. If an image file is provided, it will be
  /// used to upload a
  ///   userName (String): The `userName` parameter in the `registerWithGoogle` function is a required
  /// parameter of type `String`. It represents the username that the user wants to use for their
  /// account. It is used to update the display name of the user in the Firebase authentication system.
  ///
  /// Returns:
  ///   The function `registerWithGoogle` is returning a `Future<bool>`.
  Future registerWithGoogle({
    required GoogleSignInAccount gUser,
    File? imageFile,
    required String userName,
  }) async {
    try {
      DialogHelper.showLoading('Loading ...');
      final GoogleSignInAuthentication gAuth = await gUser.authentication;
      final credential = GoogleAuthProvider.credential(
        accessToken: gAuth.accessToken,
        idToken: gAuth.idToken,
      );
      UserCredential result = await _auth.signInWithCredential(credential);
      _auth.currentUser?.updateDisplayName(userName.trim());
      if (result.user?.uid != null) {
        // * Create new doc from user
        var newUserModel = UserModel();
        newUserModel.id = result.user?.uid;
        newUserModel.email = result.user?.email;
        newUserModel.userName = userName.trim();
        // * Upload display picture
        if (imageFile != null) {
          String? imageURL = await Storage().uploadDP(
            name:
                '${result.user?.uid}${path.extension(imageFile.path.toString())}',
            image: imageFile,
          );
          newUserModel.displayPicture = imageURL;
        } else {
          newUserModel.displayPicture = result.user?.photoURL;
        }
        Database().createNewUser(newUserModel);
        Analytics.userSignup(signUpMethod: SignupMethod.google);
      }
      DialogHelper.hideLoading();
      return true;
    } on FirebaseAuthException catch (e) {
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(
        title: 'Login Failed',
        body: e.message.toString(),
        top: false,
      );
      return false;
    } catch (e) {
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(
        title: 'Registration Failed',
        body: 'Something went wrong while trying to create your account.',
        top: false,
      );
      return false;
    }
  }

  /// The function `signInWithGoogle` attempts to sign in a user using Google authentication and handles
  /// different types of exceptions that may occur during the process.
  ///
  /// Args:
  ///   gUser (GoogleSignInAccount): The `gUser` parameter in the `signInWithGoogle` function is of type
  /// `GoogleSignInAccount` and it is required for signing in with Google. It represents the user
  /// account obtained after a successful Google sign-in process.
  ///
  /// Returns:
  ///   The function `signInWithGoogle` returns a `Future<bool>`. It returns `true` if the sign-in
  /// process is successful, and `false` if there is an error during the sign-in process.
  Future<bool> signInWithGoogle({required GoogleSignInAccount gUser}) async {
    try {
      DialogHelper.showLoading('Loading ...');
      final GoogleSignInAuthentication gAuth = await gUser.authentication;
      final credential = GoogleAuthProvider.credential(
        accessToken: gAuth.accessToken,
        idToken: gAuth.idToken,
      );
      await _auth.signInWithCredential(credential);
      AppData initialData = appData.value;
      initialData.backupEmail = gUser.email;
      AppDataController().updateData(initialData);

      DialogHelper.hideLoading();
      Analytics.userLogin(loginMethod: LoginMethod.google);
      return true;
    } on FirebaseAuthException catch (e) {
      if (kDebugMode) {
        print('Firebase login error : $e');
      }
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(
        title: 'Login Failed',
        body: e.message.toString(),
        top: false,
      );
      return false;
    } on PlatformException catch (e) {
      if (kDebugMode) {
        print('Google login error : $e');
      }
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(
        title: 'Login Failed',
        body: e.message.toString(),
        top: false,
      );
      return false;
    } catch (e) {
      if (kDebugMode) {
        print('Login Failed : $e');
      }
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(
        title: 'Login Failed',
        body: 'Something went wrong while trying to Log you in.',
        top: false,
      );
      return false;
    }
  }

  /// The `resetPassword` function sends a password reset email to the specified email address and
  /// displays success or error messages using dialog helpers.
  ///
  /// Args:
  ///   email (String): The `resetPassword` function takes a required parameter `email` of type String.
  /// This email is used to send a password reset link to the user's email address after trimming any
  /// extra spaces. If the password reset email is sent successfully, a success snackbar is displayed.
  Future<void> resetPassword({required String email}) async {
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email.trim());
      DialogHelper.successSnackBar(
        top: true,
        title: 'Success',
        body: 'Password reset link sent to ${email.trim()}',
      );
    } on FirebaseAuthException catch (e) {
      DialogHelper.errorSnackBar(
        top: true,
        title: 'Error',
        body: e.message.toString(),
      );
    }
  }

  /// The function `updateUser` in Dart handles updating user information including username, email,
  /// display picture, and password with authentication checks.
  ///
  /// Args:
  ///   username (String): The `username` parameter in the `updateUser` function is used to update the
  /// display name of the user. It allows the user to change their username or display name associated
  /// with their account.
  ///
  ///   email (String): The `email` parameter in the `updateUser` function is used to update the email
  /// address associated with the user's account. If the provided email is different from the current
  /// email associated with the user's account, and either a new password is provided or the user wants
  /// to update their email address,
  ///
  ///   displayPicture (String): The `updateUser` function you provided seems to handle updating user
  /// information in a Firebase authentication system. The `displayPicture` parameter in this function
  /// is used to update the user's profile picture.
  ///
  ///   currentPassword (String): The `currentPassword` parameter in the `updateUser` function is used
  /// to verify the user's current password before allowing certain actions like updating the email or
  /// changing the password. It is necessary for security purposes to ensure that the user making
  /// changes to their account is the legitimate owner of the account.
  ///
  ///   newPassword (String): The `newPassword` parameter in the `updateUser` function represents the
  /// new password that the user wants to set for their account. This function is responsible for
  /// updating user information such as username, email, and display picture, as well as handling
  /// password changes and authentication based on the provided parameters.
  ///
  /// Returns:
  ///   The updateUser function returns a `Future<bool>`.
  Future<bool> updateUser({
    String? username,
    String? email,
    String? displayPicture,
    String? currentPassword,
    String? newPassword,
  }) async {
    try {
      bool passwordProvider = false;
      bool googleProvider = false;
      AuthCredential credential;
      for (var provider in _auth.currentUser!.providerData) {
        if (provider.providerId == 'google.com') {
          googleProvider = true;
        } else if (provider.providerId == 'password') {
          passwordProvider = true;
        }
      }
      await _auth.currentUser?.updatePhotoURL(displayPicture);
      await _auth.currentUser?.updateDisplayName(username);
      if (email != _auth.currentUser!.email! ||
          (newPassword != null && newPassword != '')) {
        if (email != null && EmailValidator.validate(email)) {
          if ((currentPassword == null || currentPassword == '') &&
              passwordProvider) {
            DialogHelper.hideLoading();
            DialogHelper.errorSnackBar(
              top: true,
              body: 'Password needed to perform some actions.',
            );
            return false;
          } else if (currentPassword != null &&
              currentPassword != '' &&
              passwordProvider) {
            credential = EmailAuthProvider.credential(
              email: _auth.currentUser!.email!,
              password: currentPassword,
            );
            await _auth.currentUser?.reauthenticateWithCredential(credential);
            if (userData.value.email != email) {
              await _auth.currentUser?.verifyBeforeUpdateEmail(email).then((
                value,
              ) {
                DialogHelper.successSnackBar(
                  title: 'Email sent to $email',
                  body: 'Please verify new email before updating.',
                );
              });
            }
            if (newPassword != null && newPassword != '') {
              await _auth.currentUser?.updatePassword(newPassword);
              await AccountService.instance.keepServerPassword(
                _auth.currentUser!.uid,
                newPassword,
              );
            }
          } else if (googleProvider) {
            final GoogleSignInAccount? gUser = await GoogleSignIn()
                .signInSilently();
            if (gUser != null) {
              final gAuth = await gUser.authentication;
              credential = GoogleAuthProvider.credential(
                accessToken: gAuth.accessToken,
                idToken: gAuth.idToken,
              );
              await _auth.currentUser?.reauthenticateWithCredential(credential);
              if (newPassword != null || newPassword != '') {
                credential = EmailAuthProvider.credential(
                  email: _auth.currentUser!.email!,
                  password: newPassword!,
                );
                await _auth.currentUser?.linkWithCredential(credential);
              }
            }
          }
        } else {
          DialogHelper.hideLoading();
          DialogHelper.errorSnackBar(top: true, body: 'Invalid email.');
          return false;
        }
      }
      return true;
    } on FirebaseAuthException catch (e) {
      if (kDebugMode) {
        print('Error updating auth user information : $e');
      }
    }
    return false;
  }

  /// The `logOut` function signs out the user, clears user data, and handles any FirebaseAuth
  /// exceptions that may occur.
  void logOut() async {
    if (AccountService.instance.isServer) {
      await AccountService.instance.signOutOfServer();
      await UserController.instance.clear();
      return;
    }
    try {
      await _auth.signOut();
      await GoogleSignIn().signOut();
      await UserController.instance.clear();
    } on FirebaseAuthException catch (e) {
      DialogHelper.errorSnackBar(
        title: 'Logout Failed',
        body: e.message.toString(),
        top: false,
      );
    }
  }

  /// The function `accountDeletion` attempts to delete a user account and handles success or
  /// failure scenarios with appropriate error messages.
  ///
  /// Returns:
  ///   The `accountDeletion` function returns a `Future<bool>`.
  Future<bool> accountDeletion() async {
    if (_auth.currentUser == null) return false;
    try {
      DialogHelper.showLoading('Loading ...');
      final result = await _functions.httpsCallable('deleteAccount').call({
        "uid": _auth.currentUser?.uid,
      });
      DialogHelper.hideLoading();
      if (result.data == null) {
        DialogHelper.errorSnackBar(
          title: 'Account deletion failed',
          body: 'Something went wrong',
          top: false,
        );
        return false;
      }
      if (result.data['success']) {
        Analytics.logEvent(
          name: 'Account deletion',
          parameters: {'Uid': _auth.currentUser?.uid},
        );
        return true;
      } else {
        DialogHelper.errorSnackBar(
          title: 'Account deletion failed',
          body: result.data['error'].toString(),
          top: false,
        );
        return false;
      }
    } on FirebaseFunctionsException catch (e) {
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(
        title: 'Account deletion failed',
        body: e.message.toString(),
        top: false,
      );
      return false;
    }
  }
}
