import 'dart:io';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart';
import 'package:chirp_journal/shared/variables.dart';

/// The `Storage` class provides methods to upload, delete files from Firebase Storage, and get download
/// URLs.
class Storage {
  final _storage = FirebaseStorage.instance.ref();

  /// The function `uploadDP` uploads a file to Firebase Storage and returns the download URL, handling
  /// exceptions by returning null.
  ///
  /// Args:
  ///   name (String): The `name` parameter in the `uploadDP` function represents the name of the file
  /// or display picture that will be uploaded to Firebase Storage.
  ///
  ///   image (File): The `image` parameter is of type `File`, which represents a file that you want to
  /// upload as a display picture. This file will be uploaded to Firebase Storage as part of the
  /// `uploadDP` function.
  ///
  /// Returns:
  ///   The `uploadDP` function returns a `Future<String?>`. This means that it is a future that will
  /// eventually resolve to a `String` value or `null`. The function uploads an image file to Firebase
  /// Storage and returns the download URL of the uploaded image as a `String`, or `null` if an error
  /// occurs during the upload process.
  Future<String?> uploadDP({required String name, required File image}) async {
    try {
      final String path = 'displayPicture/$name';
      if (kDebugMode) {
        print('Uploading display picture...');
      }
      await _storage.child(path).putFile(image);
      return await _storage.child(path).getDownloadURL();
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        print(e);
      }
      return null;
    }
  }

  /// The function `uploadFile` uploads a file to Firebase Storage and returns the download URL,
  /// handling exceptions by returning null.
  ///
  /// Args:
  ///   location (String): Location is a String that represents the directory or path where the file
  /// will be uploaded to in Firebase Storage.
  ///
  ///   name (String): The `name` parameter in the `uploadFile` function represents the name of the file
  /// that will be uploaded to the specified location.
  ///
  ///   file (File): The `file` parameter in the `uploadFile` function represents the file that you want
  /// to upload to Firebase Storage. It should be of type `File`, which typically refers to a file on
  /// the device's local storage.
  ///
  /// Returns:
  ///   The `uploadFile` function returns a `Future<String?>`. This means that it returns a Future that
  /// will eventually resolve to a String or null. The String value that is returned is the download URL
  /// of the uploaded file, or null if there was an error during the upload process.
  Future<String?> uploadFile(
      {required String location,
      required String name,
      required File file}) async {
    try {
      final String path = '$location/$name';
      if (kDebugMode) {
        print('Uploading File ...');
      }
      await _storage.child(path).putFile(file);
      return await _storage.child(path).getDownloadURL();
    } on FirebaseException catch (e) {
      if (kDebugMode) {
        print(e);
      }
      return null;
    }
  }

  /// The `deleteFile` function deletes a file from Firebase Storage using the provided file URL.
  ///
  /// Args:
  ///   fileURL (String): The `fileURL` parameter in the `deleteFile` function is a required `String`
  /// that represents the URL of the file that needs to be deleted from Firebase Storage.
  Future<void> deleteFile({required String fileURL}) async {
    String userId = userData.value.id!;
    if (userId.isNotEmpty) {
      try {
        Reference storageRef = FirebaseStorage.instance.refFromURL(fileURL);
        await storageRef.delete();
        if (kDebugMode) {
          print('File deleted successfully');
        }
      } catch (e) {
        if (kDebugMode) {
          print('Failed to delete File : $e');
        }
      }
    }
  }
}
