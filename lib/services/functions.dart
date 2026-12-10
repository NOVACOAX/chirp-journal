import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'dart:isolate';
import 'dart:ui' as ui;
import 'package:archive/archive_io.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:dio/dio.dart';
import 'package:email_validator/email_validator.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/image_sampling.dart';
import 'package:chirp_journal/services/quill_json.dart';
import 'package:get_thumbnail_video/index.dart';
import 'package:local_auth/local_auth.dart';
// ignore: depend_on_referenced_packages
import 'package:markdown/markdown.dart' as md;
import 'package:markdown_quill/markdown_quill.dart';
import 'package:get/get.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:image_cropper/image_cropper.dart';
import 'package:flutter_image_gallery_saver/flutter_image_gallery_saver.dart';
import 'package:image_picker/image_picker.dart';
import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/models/user_model.dart';
import 'package:chirp_journal/widgets/audio_recorder_widget.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/database.dart';
import 'package:chirp_journal/services/entry_lookup.dart';
import 'package:chirp_journal/services/journal_import.dart';
import 'package:chirp_journal/services/let_go_log.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/services/storage.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:path/path.dart' as path;
import 'package:pdf/widgets.dart' as pw;
import 'package:side_sheet/side_sheet.dart';
import 'package:get_thumbnail_video/video_thumbnail.dart';

class AppFunctions {
  /// The function `formatFirebaseTimestamp` takes a `Timestamp` object and a `TimeFormatType` enum as
  /// input, and returns a formatted string based on the specified time format.
  ///
  /// Args:
  ///   timestamp (Timestamp): The `timestamp` parameter is of type `Timestamp`, which is a class
  /// typically used in Firebase to represent a point in time.
  ///
  ///   format (TimeFormatType): The `format` parameter in the `formatFirebaseTimestamp` function is of
  /// type `TimeFormatType`, which is an enum that specifies different time formats such as day, date,
  /// month, year, and time.
  ///
  /// Returns:
  ///   The function `formatFirebaseTimestamp` takes a `Timestamp` object and a `TimeFormatType` enum as
  /// input parameters. It converts the `Timestamp` to a `DateTime` object and then based on the
  /// `TimeFormatType` provided, it returns a specific format of the timestamp.
  String formatFirebaseTimestamp(Timestamp timestamp, TimeFormatType format) {
    DateTime dateTime = timestamp.toDate();
    switch (format) {
      case TimeFormatType.day:
        return _getDayOfWeek(dateTime);
      case TimeFormatType.date:
        return dateTime.day.toString().padLeft(2, '0');
      case TimeFormatType.month:
        return _getFullMonth(dateTime);
      case TimeFormatType.year:
        return '${dateTime.year}';
      case TimeFormatType.time:
        return '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
    }
  }

  /// The function `_getDayOfWeek` returns the abbreviated day of the week (e.g., MON, TUE) for a given
  /// `DateTime` object.
  ///
  /// Args:
  ///   dateTime (DateTime): The `_getDayOfWeek` function takes a `DateTime` object as input and returns
  /// the corresponding day of the week as a string abbreviation (e.g., 'MON' for Monday, 'TUE' for
  /// Tuesday, etc.).
  ///
  /// Returns:
  ///   The function `_getDayOfWeek` takes a `DateTime` object as input and returns the corresponding
  /// day of the week as a three-letter abbreviation (e.g., 'MON' for Monday, 'TUE' for Tuesday, etc.).
  String _getDayOfWeek(DateTime dateTime) {
    switch (dateTime.weekday) {
      case 1:
        return 'MON';
      case 2:
        return 'TUE';
      case 3:
        return 'WED';
      case 4:
        return 'THU';
      case 5:
        return 'FRI';
      case 6:
        return 'SAT';
      case 7:
        return 'SUN';
      default:
        return '';
    }
  }

  /// The function `_getFullMonth` returns the full name of a month based on the numeric value of the
  /// month in a given `DateTime` object.
  ///
  /// Args:
  ///   dateTime (DateTime): The `_getFullMonth` function you provided takes a `DateTime` object as
  /// input and returns the full name of the month corresponding to the month value in the `DateTime`
  /// object.
  ///
  /// Returns:
  ///   The function `_getFullMonth` takes a `DateTime` object as input and returns the full name of the
  /// month corresponding to the month value in the input `DateTime`. The function uses a switch
  /// statement to match the month value to the corresponding month name and returns the full month name
  /// as a string.
  String _getFullMonth(DateTime dateTime) {
    switch (dateTime.month) {
      case 1:
        return 'January';
      case 2:
        return 'February';
      case 3:
        return 'March';
      case 4:
        return 'April';
      case 5:
        return 'May';
      case 6:
        return 'June';
      case 7:
        return 'July';
      case 8:
        return 'August';
      case 9:
        return 'September';
      case 10:
        return 'October';
      case 11:
        return 'November';
      case 12:
        return 'December';
      default:
        return '';
    }
  }

  /// The function `validateName` validates a given name input based on certain criteria and returns an
  /// error message if the name is invalid or a special message if a specific name is entered.
  ///
  /// Args:
  ///   value (String): The `value` parameter is a String that represents the name input that needs to
  /// be validated.
  validateName({String? value, bool isEditing = false}) {
    if (value == null || value.isEmpty) {
      return 'Name is required.';
    }
    if (!RegExp(r"^[a-zA-Z\s\-\_'.]{3,40}$").hasMatch(value)) {
      return 'Invalid name.';
    }
    if (value == 'Hugh Herschell' && isEditing == false) {
      return 'You have found an easter egg \u{1F60A}';
    }
    return null;
  }

  /// The function `validateEmail` checks if a given email address is valid or not.
  ///
  /// Returns:
  ///   If the `validateEmail` function is called with a `value` that is either null or empty, it will
  /// return the message 'Email address is required.'. If the `value` is not null or empty but is not a
  /// valid email address according to the `EmailValidator`, it will return 'Invalid email address.'.
  /// Otherwise, if the `value` is a valid email address, it will return
  validateEmail({String? value}) {
    if (value == null || value.isEmpty) {
      return 'Email address is required.';
    }
    if (!EmailValidator.validate(value)) {
      return 'Invalid email address.';
    }
    return null;
  }

  /// The function `validateLink` checks if a given string is a valid link by verifying if it has a
  /// scheme.
  ///
  /// Returns:
  ///   If the `validateLink` function is called with a non-null and non-empty string value that does
  /// not have a scheme in its URI, it will return the message 'Link is not valid.'. Otherwise, it will
  /// return null.
  validateLink({String? value}) {
    if (value != null && value.isNotEmpty) {
      if (!Uri.tryParse(value)!.hasScheme) {
        return 'Link is not valid.';
      }
    }
    return null;
  }

  /// The function `validatePassword` checks if a password meets the minimum requirements of being at
  /// least 8 characters long and containing at least one number.
  ///
  /// Returns:
  ///   The `validatePassword` function is returning an error message if the password does not meet the
  /// required criteria.
  validatePassword({String? value, bool isEditing = false}) {
    final numericRegex = RegExp(r'[0-9]');
    bool isPasswordEightCharacters = false;
    bool hasPasswordOneNumber = false;
    if (value!.length >= 8) {
      isPasswordEightCharacters = true;
    }
    hasPasswordOneNumber = false;
    if (numericRegex.hasMatch(value)) {
      hasPasswordOneNumber = true;
    }
    if (!isPasswordEightCharacters && isEditing == false) {
      return 'Should contain at least 8 characters.';
    }
    if (!hasPasswordOneNumber && isEditing == false) {
      return 'Password must have at least one number.';
    }
    return null;
  }

  /// The function `validateConfirmPassword` checks if a password meets certain criteria and matches a
  /// confirmation password.
  ///
  /// Args:
  ///   value (String): The function `validateConfirmPassword` takes two parameters: `value` and
  /// `password`. It checks if the `value` meets certain criteria to validate a password confirmation.
  /// The `value` parameter represents the confirmation password input, and the `password` parameter
  /// represents the original password input.
  ///   password (String): The function `validateConfirmPassword` takes two parameters: `value` and
  /// `password`. It checks if the `value` meets certain criteria based on the `password` provided.
  ///
  /// Returns:
  ///   The function `validateConfirmPassword` is returning an error message if the conditions are not
  /// met. If the password provided is not at least 8 characters long, it will return 'Should contain at
  /// least 8 characters.'. If the password does not contain at least one number, it will return
  /// 'Password must have at least one number.'. If the confirmed password does not match the original
  /// password, it will return 'Passwords don't match.'. if every check passes, it returns null.
  validateConfirmPassword({
    String? value,
    String? password,
    bool isEditing = true,
  }) {
    final numericRegex = RegExp(r'[0-9]');
    bool isPasswordEightCharacters = false;
    bool hasPasswordOneNumber = false;
    if (value!.length >= 8 || password == '') {
      isPasswordEightCharacters = true;
    }
    if (numericRegex.hasMatch(value) || password == '') {
      hasPasswordOneNumber = true;
    }
    if (!isPasswordEightCharacters) {
      return 'Should contain at least 8 characters.';
    }
    if (!hasPasswordOneNumber) {
      return 'Password must have at least one number.';
    }
    if (value != password) {
      return "Passwords don't match.";
    }
    return null;
  }

  /// The `selectFiles` function allows users to select various types of files, including media,
  /// photos, images, videos, audio, and documents, with options for capturing new media or selecting
  /// from existing files.
  ///
  /// **Args**:
  ///
  ///   **type (FileSelectType)**: The `type` parameter in the `selectFiles` function is used to specify the
  /// type of files to select. It is of type `FileSelectType?`, which is an enum that can have the
  /// following values:
  ///
  ///   **lockAspectRatio (bool)**: The `lockAspectRatio` parameter in the `selectFiles` function is a
  /// boolean flag that determines whether the aspect ratio of the selected files should be locked or
  /// not during cropping. If `lockAspectRatio` is set to `true`, the aspect ratio of the cropped image
  /// will be constrained to the values specified. Defaults to false
  ///
  ///   **ratioX (double)**: The `ratioX` parameter in the `selectFiles` function is used to specify the
  /// X-axis ratio for cropping images. This parameter determines the aspect ratio of the cropped image
  /// along the X-axis. It is used in conjunction with the `ratioY` parameter to maintain the desired
  /// aspect ratio when cropping. Defaults to 1
  ///
  ///   **ratioY (double)**: The `ratioY` parameter in the `selectFiles` function represents the Y-axis
  /// ratio used for cropping images. It is used in conjunction with the `lockAspectRatio` and `ratioX`
  /// parameters to maintain a specific aspect ratio when cropping images. The `ratioY` parameter allows
  /// you to specify. Defaults to 1
  ///
  /// **Returns**:
  ///   A `Future<List<File?>>` is being returned from the `selectFiles` function.
  Future<List<File?>> selectFiles({
    FileSelectType? type,
    bool lockAspectRatio = false,
    double ratioX = 1,
    double ratioY = 1,
    List<String>? fileExtensions,
    bool allowMultiple = true,
  }) async {
    final picker = ImagePicker();
    List<File> mediaList = [];
    int osVersion = int.parse(clientInformation!.osVersion);

    if (type == FileSelectType.media) {
      if (await requestPermission(
            permissions: Platform.isIOS
                ? [Permission.mediaLibrary]
                : osVersion >= 13
                ? [Permission.photos, Permission.videos]
                : [Permission.storage],
          ) ==
          true) {
        DialogHelper.showLoading();
        final pickedFiles = await picker.pickMultipleMedia(
          imageQuality: 90,
          requestFullMetadata: false,
          limit: 10,
        );
        // final pickedFiles =
        //     await picker.pickMultiImage(imageQuality: 90, limit: 10);
        mediaList = pickedFiles.map((file) => File(file.path)).toList();
        DialogHelper.hideLoading();
      }
    } else if (type == FileSelectType.photoCapture) {
      if (await requestPermission(permissions: [Permission.camera]) == true) {
        DialogHelper.showLoading();
        if (allowMultiple) {
          var images = await picker.pickMultiImage(limit: 10, imageQuality: 90);
          mediaList = images.map((file) => File(file.path)).toList();
        } else {
          var image = await picker
              .pickImage(source: ImageSource.camera, imageQuality: 90)
              .then((value) async {
                if (value != null) {
                  File? image = await cropImage(
                    imgFile: File(value.path),
                    lockAspectRatio: lockAspectRatio,
                    ratioX: ratioX,
                    ratioY: ratioY,
                  );
                  return image;
                }
                return null;
                // Navigator.of(Get.overlayContext!).pop();
              });
          if (image != null) {
            mediaList.add(image);
          }
        }
        DialogHelper.hideLoading();
      }
    } else if (type == FileSelectType.image) {
      if (await requestPermission(
            permissions: [
              Platform.isIOS
                  ? Permission.mediaLibrary
                  : osVersion >= 13
                  ? Permission.photos
                  : Permission.storage,
            ],
          ) ==
          true) {
        DialogHelper.showLoading();
        final pickedFiles = await picker.pickMultiImage(imageQuality: 90);
        if (pickedFiles.length == 1) {
          var file = pickedFiles.first;
          File? image = await cropImage(
            imgFile: File(file.path),
            lockAspectRatio: lockAspectRatio,
            ratioX: ratioX,
            ratioY: ratioY,
          );

          if (image != null) {
            mediaList.add(image);
          }
        } else if (pickedFiles.length > 1) {
          mediaList = pickedFiles.map((file) => File(file.path)).toList();
        }
        DialogHelper.hideLoading();
      }
    } else if (type == FileSelectType.video) {
      if (await requestPermission(
            permissions: [
              Platform.isIOS
                  ? Permission.mediaLibrary
                  : osVersion >= 13
                  ? Permission.videos
                  : Permission.storage,
            ],
          ) ==
          true) {
        DialogHelper.showLoading();
        // final pickedFiles = await FilePicker.platform
        //     .pickFiles(allowMultiple: allowMultiple, type: FileType.video);
        // if (pickedFiles != null) {
        //   mediaList =
        //       pickedFiles.files.map((file) => File(file.path!)).toList();
        // }
        final pickedFile = await picker.pickVideo(source: ImageSource.gallery);
        if (pickedFile != null) {
          mediaList.add(File(pickedFile.path));
        }
        DialogHelper.hideLoading();
      }
    } else if (type == FileSelectType.videoCapture) {
      if (await requestPermission(
            permissions: [
              Platform.isIOS
                  ? Permission.mediaLibrary
                  : osVersion >= 13
                  ? Permission.videos
                  : Permission.storage,
            ],
          ) ==
          true) {
        // TODO: finish this
        DialogHelper.infoSnackBar(
          title: 'Coming soon',
          body: 'We are still working on this 😊',
        );
        // final pickedFiles = await FilePicker.platform
        //     .pickFiles(allowMultiple: true, type: FileType.video);
        // if (pickedFiles != null) {
        //   mediaList =
        //       pickedFiles.files.map((file) => File(file.path!)).toList();
        // }
      }
    } else if (type == FileSelectType.audio) {
      if (await requestPermission(
            permissions: [
              Platform.isIOS
                  ? Permission.storage
                  : osVersion >= 13
                  ? Permission.audio
                  : Permission.storage,
            ],
          ) ==
          true) {
        DialogHelper.showLoading();
        final pickedFiles = await FilePicker.platform.pickFiles(
          allowMultiple: allowMultiple,
          type: FileType.audio,
        );
        if (pickedFiles != null) {
          mediaList = pickedFiles.files
              .map((file) => File(file.path!))
              .toList();
        }
        DialogHelper.hideLoading();
      }
    } else if (type == FileSelectType.audioCapture) {
      final file = await showModalBottomSheet(
        isDismissible: false,
        context: Get.context!,
        useSafeArea: true,
        builder: (builder) {
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(builder).viewInsets.bottom,
            ),
            child: const AudioRecorderWidget(),
          );
        },
      );
      if (file != null) {
        mediaList.add(file);
        if (kDebugMode) {
          print('Media file captured: ${file.path}');
        }
      } else {
        if (kDebugMode) {
          print('No media file captured');
        }
      }
    } else if (type == FileSelectType.file) {
      List<Permission> permissions = [];
      if (!Platform.isIOS) {
        if (osVersion < 13) {
          permissions.add(Permission.storage);
        } else {
          // permissions.add(Permission.manageExternalStorage);
        }
      } else {
        permissions.add(Permission.storage);
      }
      if (await AppFunctions().requestPermission(
            permissions: permissions,
            showDialog: false,
          ) ==
          false) {
        DialogHelper.errorSnackBar(body: "Please provide storage permission!");
        return mediaList;
      } else {
        DialogHelper.showLoading();
        final pickedFiles = await FilePicker.platform.pickFiles(
          allowMultiple: allowMultiple,
          type: fileExtensions != null && fileExtensions.isNotEmpty
              ? FileType.custom
              : FileType.any,
          allowedExtensions: fileExtensions,
        );
        if (pickedFiles != null) {
          mediaList = pickedFiles.files
              .map((file) => File(file.path!))
              .toList();
        }
        DialogHelper.hideLoading();
      }
    } else {
      await showModalBottomSheet(
        context: Get.context!,
        useSafeArea: true,
        builder: (builder) {
          return Container(
            width: Get.width,
            height: Get.height * 0.15,
            margin: const EdgeInsets.only(top: 8.0),
            padding: const EdgeInsets.all(10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Expanded(
                  child: InkWell(
                    child: Column(
                      children: [
                        Icon(
                          Icons.file_present_rounded,
                          size: 40.0,
                          color: Get.theme.colorScheme.onSurface,
                        ),
                        const SizedBox(height: 5.0),
                        Text(
                          "Documents",
                          textAlign: TextAlign.center,
                          style: Get.theme.textTheme.bodyMedium?.copyWith(
                            color: Get.theme.colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                    onTap: () async {
                      List<Permission> permissions = [];
                      if (!Platform.isIOS) {
                        if (osVersion < 13) {
                          permissions.add(Permission.storage);
                        } else {
                          // permissions.add(Permission.manageExternalStorage);
                        }
                      } else {
                        permissions.add(Permission.storage);
                      }
                      if (await AppFunctions().requestPermission(
                            permissions: permissions,
                            showDialog: false,
                          ) ==
                          false) {
                        final pickedFiles = await FilePicker.platform.pickFiles(
                          allowMultiple: allowMultiple,
                          type: FileType.custom,
                          allowedExtensions: [
                            'pdf',
                            'csv',
                            'zip',
                            'doc',
                            'docx',
                            'txt',
                            'ppt',
                          ],
                        );
                        if (pickedFiles != null) {
                          mediaList = pickedFiles.files
                              .map((file) => File(file.path!))
                              .toList();
                          Navigator.of(Get.overlayContext!).pop();
                        } else {
                          Navigator.of(Get.overlayContext!).pop();
                        }
                      } else {
                        Navigator.of(Get.overlayContext!).pop();
                      }
                    },
                  ),
                ),
                Expanded(
                  child: InkWell(
                    child: Column(
                      children: [
                        Icon(
                          Icons.library_music_rounded,
                          size: 40.0,
                          color: Get.theme.colorScheme.onSurface,
                        ),
                        const SizedBox(height: 5.0),
                        Text(
                          "Audio",
                          textAlign: TextAlign.center,
                          style: Get.theme.textTheme.bodyMedium?.copyWith(
                            color: Get.theme.colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                    onTap: () async {
                      if (await requestPermission(
                            permissions: [
                              Platform.isIOS
                                  ? Permission.storage
                                  : osVersion >= 13
                                  ? Permission.audio
                                  : Permission.storage,
                            ],
                          ) ==
                          true) {
                        final pickedFiles = await FilePicker.platform.pickFiles(
                          allowMultiple: allowMultiple,
                          type: FileType.audio,
                        );
                        if (pickedFiles != null) {
                          mediaList = pickedFiles.files
                              .map((file) => File(file.path!))
                              .toList();
                          Navigator.of(Get.overlayContext!).pop();
                        } else {
                          Navigator.of(Get.overlayContext!).pop();
                        }
                      } else {
                        Navigator.of(Get.overlayContext!).pop();
                      }
                    },
                  ),
                ),
                Expanded(
                  child: InkWell(
                    child: Column(
                      children: [
                        Icon(
                          Icons.photo_library,
                          size: 40.0,
                          color: Get.theme.colorScheme.onSurface,
                        ),
                        const SizedBox(height: 5.0),
                        Text(
                          "Media",
                          textAlign: TextAlign.center,
                          style: Get.theme.textTheme.bodyMedium?.copyWith(
                            color: Get.theme.colorScheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                    onTap: () async {
                      if (await requestPermission(
                            permissions: Platform.isIOS
                                ? [Permission.mediaLibrary]
                                : osVersion >= 13
                                ? [Permission.photos, Permission.videos]
                                : [Permission.storage],
                          ) ==
                          true) {
                        final pickedFiles = await FilePicker.platform.pickFiles(
                          allowMultiple: allowMultiple,
                          type: FileType.media,
                        );
                        if (pickedFiles != null) {
                          mediaList = pickedFiles.files
                              .map((file) => File(file.path!))
                              .toList();
                          Navigator.of(Get.overlayContext!).pop();
                        } else {
                          Navigator.of(Get.overlayContext!).pop();
                        }
                      } else {
                        Navigator.of(Get.overlayContext!).pop();
                      }
                    },
                  ),
                ),
              ],
            ),
          );
        },
      );
    }
    return mediaList;
  }

  bool isImageFile(String filePath) {
    final imageExtensions = ['.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp'];
    final extension = filePath.toLowerCase();

    return imageExtensions.any((ext) => extension.endsWith(ext));
  }

  bool isVideoFile(String filePath) {
    final videoExtensions = ['.mp4', '.avi', '.mov', '.wmv', '.flv', '.mkv'];
    final extension = filePath.toLowerCase();

    return videoExtensions.any((ext) => extension.endsWith(ext));
  }

  /// The `cropImage` function uses the ImageCropper plugin to crop an image with customizable
  /// aspect ratio settings.
  ///
  /// Args:
  ///   lockAspectRatio (bool): The `lockAspectRatio` parameter in the `cropImage` function determines
  /// whether the aspect ratio of the cropped image should be locked or not. If set to `true`, the
  /// aspect ratio will be locked based on the `ratioX` and `ratioY` values provided. If set to `false`.
  /// Defaults to false
  ///   ratioX (double): The `ratioX` parameter in the `cropImage` function represents the X-axis ratio
  /// for cropping the image. It is used to specify the width ratio for the crop aspect ratio. Defaults
  /// to 1
  ///   ratioY (double): The `ratioY` parameter in the `cropImage` function you provided is used to
  /// specify the Y-axis ratio for cropping the image. It works in conjunction with the `ratioX`
  /// parameter to determine the aspect ratio for cropping the image. Defaults to 1
  ///   imgFile (File): The `imgFile` parameter in the `cropImage` function is a required parameter of
  /// type `File`. It represents the image file that you want to crop.
  ///
  /// Returns:
  ///   The `cropImage` function returns a `Future<File?>`. This means that it returns a `Future` object
  /// that will eventually resolve to either a `File` object or `null`.
  Future<File?> cropImage({
    bool lockAspectRatio = false,
    double ratioX = 1,
    double ratioY = 1,
    required File imgFile,
  }) async {
    CropAspectRatio initAspectRatio = CropAspectRatio(
      ratioX: ratioX,
      ratioY: ratioY,
    );
    final croppedFile = await ImageCropper().cropImage(
      sourcePath: imgFile.path,
      aspectRatio: lockAspectRatio == true ? initAspectRatio : null,
      uiSettings: [
        AndroidUiSettings(
          toolbarTitle: "Crop image",
          toolbarColor: Get.theme.colorScheme.surface,
          toolbarWidgetColor: Get.theme.colorScheme.onSurface,
          activeControlsWidgetColor: Get.theme.colorScheme.primary,
          backgroundColor: Get.theme.colorScheme.surface,
          initAspectRatio: CropAspectRatioPreset.original,
          showCropGrid: true,
          lockAspectRatio: lockAspectRatio,
          aspectRatioPresets: [
            CropAspectRatioPreset.square,
            CropAspectRatioPreset.ratio3x2,
            CropAspectRatioPreset.original,
            CropAspectRatioPreset.ratio4x3,
            CropAspectRatioPreset.ratio16x9,
          ],
        ),
        IOSUiSettings(
          title: "Crop image",
          cancelButtonTitle: "Cancel",
          doneButtonTitle: "Done",
          aspectRatioLockEnabled: lockAspectRatio,
          aspectRatioPickerButtonHidden: lockAspectRatio,
          resetButtonHidden: lockAspectRatio,
          rotateButtonsHidden: false,
          aspectRatioLockDimensionSwapEnabled: true,
          aspectRatioPresets: [
            CropAspectRatioPreset.original,
            CropAspectRatioPreset.square,
            CropAspectRatioPreset.ratio3x2,
            CropAspectRatioPreset.ratio4x3,
            CropAspectRatioPreset.ratio5x3,
            CropAspectRatioPreset.ratio5x4,
            CropAspectRatioPreset.ratio7x5,
            CropAspectRatioPreset.ratio16x9,
          ],
        ),
      ],
    );
    // * The picker's copy is spent either way: the crop is a new file, and a
    // * cancelled crop adds nothing. Only ever deletes a temporary copy.
    if (croppedFile?.path != imgFile.path) await deleteTempCopy(imgFile);
    if (croppedFile != null) {
      imageCache.clear();
      return File(croppedFile.path);
    }
    return null;
  }

  /// The `formatDuration` function formats a given Duration into a string representation of
  /// hours, minutes, and seconds.
  ///
  /// Args:
  ///   duration (Duration): The `formatDuration` function you provided takes a `Duration` object as a
  /// parameter.
  ///
  /// Returns:
  ///   The function `formatDuration` returns a formatted string representing the duration provided as
  /// input. The format of the returned string is in the format "hh:mm:ss" where hh represents hours, mm
  /// represents minutes, and ss represents seconds.
  String formatDuration({required Duration duration}) {
    String formattedDuration = '';

    if (duration.inHours > 0) {
      formattedDuration += '${duration.inHours}:';
    }

    formattedDuration +=
        '${(duration.inMinutes % 60).toString().padLeft(2, '0')}:${(duration.inSeconds % 60).toString().padLeft(2, '0')}';

    return formattedDuration;
  }

  Map<String, String> getLinkInfo(String link) {
    String name;
    String extension;

    // * Extract name
    final nameStartIndex = link.indexOf('___');
    final nameEndIndex = link.indexOf('?');
    if (nameStartIndex != -1 && nameEndIndex != -1) {
      name = link.substring(nameStartIndex + 3, nameEndIndex);
      // * Replace URL encoded characters
      name = Uri.decodeComponent(name);
    } else {
      name = 'Document';
    }

    // * Extract extension
    final dotIndex = name.lastIndexOf('.');
    if (dotIndex != -1) {
      extension = name.substring(dotIndex + 1);
    } else {
      final extensionRegex = RegExp(r'\.(.{3,4})\?');
      final match = extensionRegex.firstMatch(link);
      if (match != null) {
        extension = match.group(1)!;
        if (name == 'Document') {
          name += '.$extension';
        }
      } else {
        extension = '';
      }
    }

    return {'name': name, 'extension': extension};
  }

  /// The function `requestPermission` checks and requests permissions, displaying error messages if
  /// necessary, and returns a boolean indicating if all permissions are granted.
  ///
  /// Args:
  ///   permissions (List<Permission>): The `permissions` parameter in the `requestPermission` function
  /// is a required list of `Permission` objects. These `Permission` objects represent different
  /// types of permissions that the app needs to function properly, such as camera, location, or storage
  /// permissions. The function loops through each permission in the list
  ///
  /// Returns:
  ///   The function `requestPermission` returns a `Future<bool>` which indicates whether all the
  /// requested permissions were granted or not. It returns `true` if all permissions were granted, and
  /// `false` if any permission was not granted or permanently denied.
  Future<bool> requestPermission({
    required List<Permission> permissions,
    bool showDialog = true,
  }) async {
    if (permissions.isEmpty) return true;
    bool allGranted = true;
    for (var permission in permissions) {
      if (await permission.isGranted == false) {
        var result = await permission.request();
        if (result == PermissionStatus.permanentlyDenied) {
          allGranted = false;
          if (showDialog) {
            DialogHelper.errorSnackBar(
              title: '$permission Permission Permanently Denied',
              body: 'Please provide the required permissions to continue.',
              top: true,
            );
          }
          openAppSettings();
        } else if (result != PermissionStatus.granted) {
          allGranted = false;
          if (showDialog) {
            DialogHelper.errorSnackBar(
              title: 'Permission not provided',
              body: 'Please provide the required permissions to continue.',
              top: true,
            );
          }
        }
      }
    }
    return allGranted;
  }

  /// The function `saveFile` in Dart saves a file either from an online link or a local file to a
  /// specified directory based on the file type.
  ///
  /// Args:
  ///   isOnline (bool): A boolean value indicating whether the operation is online or not.
  ///
  ///   link (String): The `link` parameter in the `saveFile` function is a nullable String that
  /// represents the URL link from which the file needs to be downloaded if the `isOnline` flag is true.
  ///
  ///   file (File): The `file` parameter in the `saveFile` function represents a `File` object that you
  /// can pass to the function. This `File` object typically contains the data that you want to save or
  /// copy to a specific location based on the other parameters provided to the function.
  ///
  ///   name (String): The `name` parameter in the `saveFile` function is a required parameter of type
  /// `String`. It is used to specify the name of the file that will be saved.
  ///
  ///   type (Filetype): The `type` parameter in the `saveFile` function represents the type of file
  /// being saved. It is an enum called `Filetype` which likely has different options such as `image`,
  /// `video`, `audio`, or `doc` to specify the type of file being saved. The function
  ///
  /// Returns:
  ///   The `saveFile` function returns a `Future<String?>`.
  Future<String?> saveFile({
    required bool isOnline,
    String? link,
    File? file,
    required String name,
    required Filetype type,
  }) async {
    Directory? directory;

    if (appData.value.directory != null) {
      directory = Directory(appData.value.directory!);
    }
    if (directory == null) return null;

    final Dio dio = Dio();
    try {
      File? saveFile;
      if (type == Filetype.image) {
        saveFile = File("${directory.path}/media/images/$name");
      } else if (type == Filetype.video) {
        saveFile = File("${directory.path}/media/videos/$name");
      } else if (type == Filetype.audio) {
        saveFile = File("${directory.path}/media/audio/$name");
      } else if (type == Filetype.doc) {
        saveFile = File("${directory.path}/media/documents/$name");
      }

      if (!await directory.exists()) {
        await directory.create(recursive: true);
      }

      if (isOnline && (link?.isNotEmpty ?? false)) {
        if (type == Filetype.image || type == Filetype.video) {
          if (await directory.exists()) {
            await dio.download(
              link!,
              saveFile?.path,
              onReceiveProgress: (received, total) {},
            );
            if (Platform.isIOS) {
              await FlutterImageGallerySaver.saveFile(saveFile!.path);
            }
            return saveFile?.path;
          }
        } else {
          if (await directory.exists()) {
            await dio.download(
              link!,
              saveFile?.path,
              onReceiveProgress: (received, total) {},
            );
            return saveFile?.path;
          }
        }
      } else if (!isOnline && (file != null)) {
        // * Create the saveFile and copy the file to it then return filepath
        if (saveFile != null) {
          if (!await saveFile.exists()) {
            await saveFile.parent.create(recursive: true);
            await saveFile.create();
          }
          await file.copy(saveFile.path);
          return saveFile.path;
        } else {
          return null;
        }
      }
      return null;
    } catch (e) {
      if (kDebugMode) {
        print(e);
      }
    }
    return null;
  }

  /// The function `deleteFile` deletes a specified file based on its name, type, or file path.
  ///
  /// Args:
  ///   name (String): The `name` parameter represents the name of the file you want to delete.
  ///
  ///   type (Filetype): The `type` parameter in the `deleteFile` function represents the type of file
  /// to be deleted. It is of type `Filetype?`, which is an enum that likely contains values such as
  /// `image`, `video`, `audio`, or `doc` to specify different types of files.
  ///
  ///   filePath (String): The `filePath` parameter in the `deleteFile` function represents the path to
  /// the file that you want to delete. It is a string that specifies the location of the file on the
  /// file system.
  ///
  /// Returns:
  ///   The function `deleteFile` returns a `Future<bool>`.
  Future<bool> deleteFile({
    String? name,
    Filetype? type,
    String? filePath,
  }) async {
    Directory? directory;
    if (appData.value.directory != null) {
      directory = Directory(appData.value.directory!);
    }
    if (directory == null) return false;

    File? file;
    if (name != null && type != null) {
      if (type == Filetype.image) {
        file = File("${directory.path}/media/images/$name");
      } else if (type == Filetype.video) {
        file = File("${directory.path}/media/videos/$name");
      } else if (type == Filetype.audio) {
        file = File("${directory.path}/media/audio/$name");
      } else if (type == Filetype.doc) {
        file = File("${directory.path}/media/documents/$name");
      }
    } else if (filePath != null) {
      file = File(filePath);
    } else {
      return false;
    }

    if (await file!.exists()) {
      // * If file is in images folder, also delete resized versions
      if (file.path.contains('/media/images/')) {
        forgetThumbnail(file.path);
        try {
          final imagesDir = Directory('${directory.path}/media/images');
          if (await imagesDir.exists()) {
            final files = imagesDir.listSync();
            for (var entity in files) {
              if (entity.path.startsWith(file.path) &&
                  entity.path != file.path) {
                entity.deleteSync();
                if (kDebugMode) {
                  print('Deleted resized version: ${entity.path}');
                }
              }
            }
          }
        } catch (e) {
          if (kDebugMode) print('Error deleting resized images: $e');
        }
      }

      // * Never throws: a file that vanished or won't go mustn't stop an
      // * entry's deletion or the rest of a batch.
      try {
        await file.delete();
      } on FileSystemException catch (e) {
        if (kDebugMode) print('Could not delete $file: $e');
        return false;
      }
      if (kDebugMode) {
        print('File deleted: $file');
      }
      return true;
    } else {
      if (kDebugMode) {
        print('File not found: $file');
      }
    }
    return false;
  }

  /// The `getDirectory` function handles requesting permissions and returning the appropriate
  /// directory based on the platform and file type specified.
  ///
  /// Args:
  ///   type (Filetype): The `type` parameter in the `getDirectory` function specifies the type of files
  /// (image or video) that the directory will be used for. It has a default value of `Filetype.image`,
  /// indicating that the function will primarily deal with image files unless specified otherwise.
  /// Defaults to Filetype
  ///
  /// Returns:
  ///   The `getDirectory` function returns a `Future<Directory?>`. This means that it returns a future
  /// that will eventually resolve to either a `Directory` object or `null`.
  Future<Directory?> getDirectory({
    Filetype type = Filetype.image,
    bool showDialog = true,
  }) async {
    Directory? directory;
    if (Platform.isAndroid) {
      // * Assuming clientInformation is available and osVersion is a valid string representing an integer
      int osVersion = int.parse(clientInformation!.osVersion);

      // * Request permissions based on Android version and media type
      bool prompted = osVersion >= 13
          ? type == Filetype.image || type == Filetype.video
                ? await requestPermission(
                    permissions: [Permission.videos, Permission.photos],
                    showDialog: showDialog,
                  )
                : true
          : true;

      if (prompted) {
        // * Get external storage directory and modify the path
        directory = await getApplicationDocumentsDirectory();
        String newPath = "";
        List<String> paths = directory.path.split("/");
        for (int x = 1; x < paths.length; x++) {
          String folder = paths[x];
          if (folder != "Android") {
            newPath += "/$folder";
          } else {
            break;
          }
        }
        directory = Directory(newPath);
        Directory directoryCreated = await directory.create(recursive: true);
        return directoryCreated;
      } else {
        return null;
      }
    } else {
      // * Handle iOS-specific permissions and directory paths
      if (type == Filetype.image || type == Filetype.video) {
        if (await requestPermission(
          permissions: [Permission.photos, Permission.videos],
        )) {
          directory = await getTemporaryDirectory();
          // TODO: modify the download code
          return directory;
        } else {
          return null;
        }
      } else {
        if (await requestPermission(permissions: [Permission.storage])) {
          directory = await getApplicationDocumentsDirectory();
          String newPath = "${directory.path}/chirp_journal";
          directory = Directory(newPath);
          Directory directoryCreated = await directory.create(recursive: true);
          return directoryCreated;
        } else {
          return null;
        }
      }
    }
  }

  /// The function `getFile` retrieves a file based on the specified type and name within a directory.
  ///
  /// Args:
  ///   type (Filetype): The `type` parameter in the `getFile` function represents the type of file you
  /// are trying to retrieve. It is an enum called `Filetype` which can have values like `image`,
  /// `video`, `audio`, or `doc` based on the file type you are looking for.
  ///
  ///   name (String): The `name` parameter in the `getFile` function represents the name of the file
  /// that you want to retrieve. It is used to construct the file path based on the file type specified.
  ///
  /// Returns:
  ///   The function `getFile` returns a `File` object if the file exists in the specified directory
  /// based on the provided `Filetype` and `name`. If the file does not exist or if the directory is not
  /// set, it returns `null`.
  Future<File?> getFile({required Filetype type, required String name}) async {
    Directory? directory;
    if (appData.value.directory != null) {
      directory = Directory(appData.value.directory!);
    }
    if (directory == null || name.isEmpty) return null;

    File? localFile;

    if (type == Filetype.image) {
      localFile = File("${directory.path}/media/images/$name");
    } else if (type == Filetype.video) {
      localFile = File("${directory.path}/media/videos/$name");
    } else if (type == Filetype.audio) {
      localFile = File("${directory.path}/media/audio/$name");
    } else if (type == Filetype.doc) {
      localFile = File("${directory.path}/media/documents/$name");
    }

    if (localFile != null) {
      bool fileExists = await localFile.exists();
      if (fileExists) {
        return localFile;
      }
    }
    return null;
  }

  /// This Dart function generates file paths based on the specified file type and name within a given
  /// directory.
  ///
  /// Args:
  ///   type (Filetype): The `type` parameter in the `getFilePath` function represents the type of file
  /// for which you want to get the file path. It is an enum type called `Filetype` which can have
  /// values like `image`, `video`, `audio`, or `doc`. The function then constructs the
  ///   name (String): The `name` parameter in the `getFilePath` function represents the name of the
  /// file for which you want to get the file path. It is used to construct the file path based on the
  /// file type specified.
  ///
  /// Returns:
  ///   The function `getFilePath` returns a `String` representing the file path based on the provided
  /// `Filetype` and `name`. The file path is constructed using the directory path and appending the
  /// appropriate subdirectory based on the file type. If the directory is not available or the name is
  /// empty, the function returns `null`.
  String? getFilePath({required Filetype type, required String name}) {
    Directory? directory;
    if (appData.value.directory != null) {
      directory = Directory(appData.value.directory!);
    }
    if (directory == null || name.isEmpty) return null;

    if (type == Filetype.image) {
      return "${directory.path}/media/images/$name";
    } else if (type == Filetype.video) {
      return "${directory.path}/media/videos/$name";
    } else if (type == Filetype.audio) {
      return "${directory.path}/media/audio/$name";
    } else if (type == Filetype.doc) {
      return "${directory.path}/media/documents/$name";
    }
    return null;
  }

  /// The function `editProfile` in Dart is used to update a user's profile information, including their
  /// display picture, username, email, and password.
  ///
  /// Args:
  ///   displayPicture (File): A File object representing the new display picture selected by the user.
  /// It can be null if the user did not change their display picture.
  ///
  ///   displayPictureChanged (bool): The `displayPictureChanged` parameter is a required boolean value
  /// that indicates whether the display picture has been changed by the user.
  ///
  ///   userName (String): The `userName` parameter in the `editProfile` function is a required
  /// parameter of type String. It is used to update the user's username in the user profile.
  ///
  ///   email (String): The `email` parameter in the `editProfile` function is a required parameter of
  /// type `String`. It is used to update the email address of the user in the database.
  ///
  ///   currentPassword (String): The `currentPassword` parameter in the `editProfile` function is a
  /// String type parameter that represents the current password of the user. It is used for
  /// authentication purposes when updating the user's profile information.
  ///
  ///   newPassword (String): The `newPassword` parameter in the `editProfile` function is a String type
  /// variable that represents the new password that the user wants to set for their account. This
  /// parameter allows the user to update their password when editing their profile information.
  ///
  /// Returns:
  ///   The `editProfile` function returns a `Future<bool>`. It returns `true` if the user profile was
  /// successfully updated, and `false` if the update was unsuccessful.
  Future<bool> editProfile({
    File? displayPicture,
    required bool displayPictureChanged,
    required String userName,
    required String email,
    String? currentPassword,
    String? newPassword,
  }) async {
    String userId = userData.value.id!;
    String? currentDisplayPicture = userData.value.displayPicture;
    if (AccountService.instance.isServer) {
      // * The photo lives inside the server profile, not Firebase Storage.
      if (displayPictureChanged) {
        try {
          await AccountService.instance.updateServerProfile(
            photo: displayPicture,
            removePhoto: displayPicture == null,
          );
        } on AccountException catch (e) {
          DialogHelper.errorSnackBar(top: true, body: e.message);
          return false;
        }
      }
      return Database().updateUser(
        user: UserModel(
          id: userId,
          displayPicture: currentDisplayPicture,
          userName: userName,
          email: email,
          driveBackup: userData.value.driveBackup,
          backupMedia: userData.value.backupMedia,
        ),
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
    }
    if (userId.isNotEmpty) {
      String? displayPictureUrl;
      if (displayPictureChanged && displayPicture != null) {
        String name =
            '$userId${path.extension(displayPicture.path.toString())}';
        displayPictureUrl = await Storage().uploadDP(
          name: name,
          image: displayPicture,
        );
      }
      UserModel user = UserModel(
        id: userId,
        displayPicture: displayPictureChanged
            ? displayPictureUrl
            : currentDisplayPicture,
        userName: userName,
        email: email,
        // * updateUser writes these too; carry them over so editing the
        // * profile doesn't switch Drive backup off.
        driveBackup: userData.value.driveBackup,
        backupMedia: userData.value.backupMedia,
      );
      bool res = await Database().updateUser(
        user: user,
        currentPassword: currentPassword,
        newPassword: newPassword,
      );
      if (res) return true;
    }
    return false;
  }

  /// Where [generateThumbnail] keeps the thumbnail for [videoName] (a file
  /// name or path).
  Future<File> videoThumbnailFile(String videoName) async {
    final tempDir = await getTemporaryDirectory();
    final videoFileName = videoName.split('/').last.split('.').first;
    return File('${tempDir.path}/$videoFileName.png');
  }

  /// Deletes the cached thumbnail [generateThumbnail] made for [videoName].
  /// Never throws.
  Future<void> deleteVideoThumbnail(String videoName) async {
    try {
      final file = await videoThumbnailFile(videoName);
      if (await file.exists()) await file.delete();
    } catch (e) {
      if (kDebugMode) print('Could not delete video thumbnail: $e');
    }
  }

  /// Deletes [file] if it is a temporary copy a picker, cropper or recorder
  /// left in the app's cache or temp folder, now that it has been copied
  /// into app storage. Never touches anything else, nor media storage
  /// (which is under the temp folder on iOS). Never throws.
  Future<bool> deleteTempCopy(File file) async {
    try {
      final target = path.canonicalize(file.path);
      final media = appData.value.directory;
      if (media != null &&
          media.isNotEmpty &&
          path.isWithin(path.canonicalize('$media/media'), target)) {
        return false;
      }
      final roots = [path.canonicalize(Directory.systemTemp.path)];
      try {
        roots.add(path.canonicalize((await getTemporaryDirectory()).path));
      } catch (_) {
        // * No path_provider (tests): the system temp folder still counts.
      }
      if (!roots.any((root) => path.isWithin(root, target))) return false;
      if (!await file.exists()) return false;
      await file.delete();
      return true;
    } catch (e) {
      if (kDebugMode) print('Could not delete temporary copy: $e');
      return false;
    }
  }

  /// Deletes the folders image_picker copies gallery picks into (named by
  /// a random UUID in the cache) made since [since]. It keeps the original
  /// there when it hands back a re-encoded copy, so after a rant's media is
  /// saved this removes the last copy outside app storage. Never throws.
  Future<void> deletePickerCopies({required DateTime since}) async {
    try {
      final cache = Directory((await getTemporaryDirectory()).path);
      if (!await cache.exists()) return;
      final uuid = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
      );
      await for (final entity in cache.list(followLinks: false)) {
        if (entity is! Directory) continue;
        if (!uuid.hasMatch(path.basename(entity.path))) continue;
        // * Some file systems keep whole seconds only.
        final changed = (await entity.stat()).modified;
        if (changed.isBefore(since.subtract(const Duration(seconds: 2)))) {
          continue;
        }
        await entity.delete(recursive: true);
      }
    } catch (e) {
      if (kDebugMode) print('Could not delete picker copies: $e');
    }
  }

  /// This function generates a thumbnail image from a video file and returns a File object
  /// representing the thumbnail.
  ///
  /// **Args:**
  ///
  ///   **videoPath (String)**: The `videoPath` parameter is the path to the video file for which you want
  /// to generate a thumbnail.
  ///
  ///   **height (double)**: The `height` parameter in the `generateThumbnail` function represents the
  /// desired height of the thumbnail image that will be generated from the video. It is of type
  /// `double` and is required for the function to execute properly.
  ///
  ///   **aspectRatio (double)**: The `aspectRatio` parameter typically refers to the ratio of the width to
  /// the height of an image or video. It is calculated by dividing the width by the height. For
  /// example, a common aspect ratio for videos is 16:9, which means the width is 16 units and the
  /// height
  ///
  /// **Returns**:
  ///   A `Future<File?>` is being returned. This function generates a thumbnail image file from a video
  /// file located at the specified `videoPath`. If the thumbnail is successfully generated, a `File`
  /// object representing the thumbnail image file is returned. If an error occurs during the process,
  /// or if the thumbnail generation fails, `null` is returned.
  Future<File?> generateThumbnail({
    required String videoPath,
    required double height,
    required double aspectRatio,
  }) async {
    try {
      // * In the temporary directory, named after the video.
      final File thumbnailFile = await videoThumbnailFile(videoPath);
      final String thumbnailPath = thumbnailFile.path;

      // * Check if the thumbnail already exists
      if (await thumbnailFile.exists()) {
        return thumbnailFile;
      }

      // * The video may not be here yet (sync still downloading it). The
      // * plugin reports that as a MissingPluginException, so check first.
      if (!await File(videoPath).exists()) return null;

      // * Generate the thumbnail
      final thumbnail = await VideoThumbnail.thumbnailFile(
        video: videoPath,
        thumbnailPath: thumbnailPath,
        imageFormat: ImageFormat.PNG,
        maxHeight: height.toInt(),
        quality: 75,
      );

      return File(thumbnail.path);
    } catch (e) {
      if (kDebugMode) {
        print('Error generating thumbnail: $e');
      }
      return null;
    }
  }

  /// The function `updateLabels` allows users to update labels for a journal entry in a dialog with
  /// input chips and text field, and returns a boolean indicating if the labels were updated.
  ///
  /// Args:
  ///   entryId (String): The `entryId` parameter is a required `String` that represents the unique
  /// identifier of the journal entry that you want to update the labels for.
  ///   labelController (TextEditingController): The `labelController` parameter in the `updateLabels`
  /// function is of type `TextEditingController`. It is used to control the text field where users can
  /// input new labels to be added to the entry. This controller allows you to interact with the text
  /// field, retrieve its current value, set a new
  ///
  /// Returns:
  ///   The `updateLabels` function returns a `Future<bool>`.
  Future<bool> updateLabels({
    required String entryId,
    required TextEditingController labelController,
  }) async {
    if (entryId.isEmpty) return false;
    final entry = findEntry(entryId);
    if (entry == null) return false;
    RxList<String> newLabels = RxList<String>.from(entry.labels ?? []);
    final RxList<String> allLabels = RxList([]);
    bool updatedLabels = false;

    // * Initialize allLabels with unique titles from compiledJournalEntriesList
    Set<String> uniqueLabels = Set<String>.from(
      compiledJournalEntriesList
          .where((item) => item['type'] == SearchType.label)
          .map((item) => item['title']),
    );

    // * Add initial labels to allLabels
    allLabels.assignAll(uniqueLabels.toList());

    // * Watch for changes in newLabels and update allLabels with unique values
    ever(newLabels, (_) {
      uniqueLabels.addAll(newLabels);
      allLabels.assignAll(uniqueLabels.toList());
    });

    if (MediaQuery.of(Get.context!).size.width > 600) {
      await SideSheet.right(
        context: Get.context!,
        sheetBorderRadius: 16,
        width: 400,
        sheetColor: Get.theme.colorScheme.surface,
        body: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          child: Column(
            children: [
              ListTile(
                contentPadding: const EdgeInsets.all(0.0),
                title: Text(
                  'Update entry tags',
                  style: Get.theme.textTheme.headlineSmall,
                ),
                trailing: IconButton(
                  onPressed: () {
                    Navigator.of(Get.overlayContext!).pop();
                  },
                  icon: const Icon(Icons.close),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    spacing: 12.0,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: labelController,
                        decoration: const InputDecoration(hintText: 'Tag'),
                        onSubmitted: (value) {
                          if (value.length > 2) {
                            newLabels.add(value.trim());
                            labelController.clear();
                          }
                        },
                      ),
                      Wrap(
                        spacing: 8,
                        children: List.generate(
                          compiledJournalEntriesList.length,
                          (index) {
                            var label = compiledJournalEntriesList[index];
                            if (label['type'] == SearchType.label) {
                              return Chip(
                                label: Text(label['title']),
                                deleteIcon: const Icon(Icons.add, size: 15),
                                onDeleted: () {
                                  if (newLabels.contains(label['title'])) {
                                    newLabels.remove(label['title']);
                                  } else {
                                    newLabels.add(label['title']);
                                  }
                                },
                              );
                            } else {
                              return const SizedBox.shrink();
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(),
              Row(
                spacing: 8.0,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () {
                      Navigator.of(Get.overlayContext!).pop();
                    },
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: () async {
                      if ((entry.labels ?? []) != newLabels) {
                        DialogHelper.showLoading();
                        entry.labels = newLabels;
                        await JournalEntriesController.instance
                            .saveEntriesToLocalStorage(entry);
                        DialogHelper.hideLoading();
                        updatedLabels = true;
                      }
                      Navigator.of(Get.overlayContext!).pop();
                    },
                    child: const Text('Update'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    } else {
      await showModalBottomSheet(
        context: Get.context!,
        useSafeArea: true,
        builder: (context) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
          child: Column(
            children: [
              ListTile(
                contentPadding: const EdgeInsets.all(0.0),
                title: Text(
                  'Update entry tags',
                  style: Get.theme.textTheme.headlineSmall,
                ),
                trailing: IconButton(
                  onPressed: () {
                    Navigator.of(Get.overlayContext!).pop();
                  },
                  icon: const Icon(Icons.close),
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    spacing: 12.0,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: labelController,
                        decoration: const InputDecoration(hintText: 'Tag'),
                        onSubmitted: (value) {
                          if (value.length > 2) {
                            newLabels.add(value.trim());
                            labelController.clear();
                          }
                        },
                      ),
                      Obx(() {
                        return Wrap(
                          spacing: 8,
                          children: allLabels.map((label) {
                            bool isSelected = newLabels.contains(label);
                            return Chip(
                              label: Text(label),
                              backgroundColor: isSelected
                                  ? Get.theme.colorScheme.secondaryContainer
                                  : Get.theme.colorScheme.surface,
                              labelStyle: Get.theme.textTheme.labelMedium
                                  ?.copyWith(
                                    color: Get
                                        .theme
                                        .colorScheme
                                        .onSecondaryContainer,
                                  ),
                              deleteIcon: Icon(
                                isSelected ? Icons.close : Icons.add,
                              ),
                              onDeleted: () {
                                if (isSelected) {
                                  newLabels.remove(label);
                                } else {
                                  newLabels.add(label);
                                }
                              },
                            );
                          }).toList(),
                        );
                      }),
                    ],
                  ),
                ),
              ),
              const Divider(),
              Row(
                spacing: 8.0,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    onPressed: () {
                      Navigator.of(Get.overlayContext!).pop();
                    },
                    child: const Text('Cancel'),
                  ),
                  TextButton(
                    onPressed: () async {
                      if ((entry.labels ?? []) != newLabels) {
                        DialogHelper.showLoading();
                        entry.labels = newLabels;
                        await JournalEntriesController.instance
                            .saveEntriesToLocalStorage(entry);
                        DialogHelper.hideLoading();
                        updatedLabels = true;
                      }
                      Navigator.of(Get.overlayContext!).pop();
                    },
                    child: const Text('Update'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }
    labelController.clear();
    return updatedLabels;
  }

  // Padding _updateLabels(
  //     RxList<String> newLabels, TextEditingController labelController) {
  //   return Padding(
  //     padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
  //     child: Column(
  //       children: [
  //         ListTile(
  //           contentPadding: const EdgeInsets.all(0.0),
  //           title: Text(
  //             'Update entry tags',
  //             style: Get.theme.textTheme.headlineSmall,
  //           ),
  //           trailing: IconButton(
  //             onPressed: () {
  //               Navigator.of(Get.overlayContext!).pop();
  //             },
  //             icon: const Icon(Icons.close),
  //           ),
  //         ),
  //         Expanded(
  //           child: SingleChildScrollView(
  //             physics: const BouncingScrollPhysics(),
  //             child: Column(
  //               spacing: 12.0,
  //               crossAxisAlignment: CrossAxisAlignment.start,
  //               children: [
  //                 TextField(
  //                   controller: labelController,
  //                   decoration: const InputDecoration(
  //                     hintText: 'Tag',
  //                   ),
  //                   onSubmitted: (value) {
  //                     if (value.length > 2) {
  //                       newLabels.add(value.trim());
  //                       labelController.clear();
  //                     }
  //                   },
  //                 ),
  //                  Wrap(
  //           spacing: 8,
  //           children: List.generate(
  //             compiledJournalEntriesList.length,
  //             (index) {
  //               var label = compiledJournalEntriesList[index];
  //               if (label['type'] == SearchType.label) {
  //                 return Chip(
  //                   label: Text(label['title']),
  //                   deleteIcon: const Icon(
  //                     Icons.add,
  //                     size: 15,
  //                   ),
  //                   onDeleted: () {
  //                     if (newLabels.contains(label['title'])) {
  //                       newLabels.remove(label['title']);
  //                     } else {
  //                       newLabels.add(label['title']);
  //                     }
  //                   },
  //                 );
  //               } else {
  //                 return const SizedBox.shrink();
  //               }
  //             },
  //           ),
  //         ),
  //               ],
  //             ),
  //           ),
  //         ),
  //         const Divider(),
  //         Row(
  //           spacing: 8.0,
  //           mainAxisAlignment: MainAxisAlignment.end,
  //           children: [
  //             TextButton(
  //               onPressed: () {
  //                 Navigator.of(Get.overlayContext!).pop();
  //               },
  //               child: const Text('Cancel'),
  //             ),
  //             TextButton(
  //               onPressed: () async {
  //                 if ((entry.labels ?? []) != newLabels) {
  //                   DialogHelper.showLoading();
  //                   entry.labels = newLabels;
  //                   await JournalEntriesController.instance
  //                       .saveEntriesToLocalStorage(entry);
  //                   DialogHelper.hideLoading();
  //                   updatedLabels = true;
  //                 }
  //                 Navigator.of(Get.overlayContext!).pop();
  //               },
  //               child: const Text('Update'),
  //             ),
  //           ],
  //         ),
  //       ],
  //     ),
  //   );
  // }

  /// The function `changeDate` allows the user to update the date and time of a journal entry.
  ///
  /// Args:
  ///   entryId (String): The `changeDate` function takes an `entryId` parameter, which is a required
  /// `String` representing the ID of the journal entry that needs to be updated with a new date and
  /// time.
  ///
  /// Returns:
  ///   The function `changeDate` returns a `Future<bool>`. It returns `true` if the entry's timestamp
  /// is successfully updated with a new date and time, and `false` in all other cases such as if the
  /// `entryId` is empty, the entry with the specified ID is not found, the user cancels the date or
  /// time selection, or if the new date and time are
  Future<bool> changeDate({required String entryId}) async {
    if (entryId.isEmpty) return false;
    final entry = findEntry(entryId);
    if (entry == null) return false;

    DateTime? selectedDate = await showDatePicker(
      context: Get.context!,
      initialDate: entry.timestamp,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );

    if (selectedDate != null) {
      TimeOfDay? selectedTime = await showTimePicker(
        context: Get.context!,
        initialTime: TimeOfDay.fromDateTime(entry.timestamp ?? DateTime.now()),
      );

      if (selectedTime != null) {
        DateTime newDateTime = DateTime(
          selectedDate.year,
          selectedDate.month,
          selectedDate.day,
          selectedTime.hour,
          selectedTime.minute,
        );

        if (entry.timestamp != newDateTime) {
          DialogHelper.showLoading();
          entry.timestamp = newDateTime;
          await JournalEntriesController.instance.saveEntriesToLocalStorage(
            entry,
          );
          DialogHelper.hideLoading();
          return true;
        }
      }
    }

    return false;
  }

  /// This Dart function retrieves journal entries by filtering them based on a specific date range.
  ///
  /// Args:
  ///   date (DateTime): The `getEntriesByDate` function takes a `DateTime` object as a parameter named
  /// `date`. This `DateTime` object represents a specific date for which we want to retrieve journal
  /// entries. The function will filter the list of journal entries to include only those that fall
  /// within the given date range.
  ///
  /// Returns:
  ///   The `getEntriesByDate` function returns a list of `JournalModel` entries that fall within the
  /// date specified as the parameter. The function filters the `journalEntriesList` to include only
  /// entries with timestamps that are after the start of the specified date and before the end of the
  /// specified date.
  List<JournalModel> getEntriesByDate(DateTime date) {
    // * Create a new DateTime object with the same year, month, and day, but without the time
    DateTime startOfDay = DateTime(date.year, date.month, date.day);

    // * Create another DateTime object representing the end of that day
    DateTime endOfDay = startOfDay.add(const Duration(days: 1));

    // * Filter the journal entries list to include only those within the given date range
    return journalEntriesList.where((entry) {
      return entry.timestamp!.isAfter(startOfDay) &&
          entry.timestamp!.isBefore(endOfDay);
    }).toList();
  }

  /// The function calculates the number of consecutive days with journal entries and updates the streak
  /// value in the app data.
  ///
  /// Args:
  ///   journalEntriesList (List<JournalModel>): A list of journal entries containing timestamp
  /// information.
  ///
  /// Returns:
  ///   The function `getConsecutiveDaysWithEntries` is returning `void`, which means it does not return
  /// any value. It updates the streak value in the `AppData` object and then updates the data using
  /// `AppDataController()`.
  void getConsecutiveDaysWithEntries(List<JournalModel> journalEntriesList) {
    // * Create a set to store the dates with entries
    Set<DateTime> entryDates = {};

    // * Fill the set with dates from the journal entries
    for (var entry in journalEntriesList) {
      DateTime entryDate = DateTime(
        entry.timestamp!.year,
        entry.timestamp!.month,
        entry.timestamp!.day,
      );
      entryDates.add(entryDate);
    }

    // * Get today's date without time
    DateTime today = DateTime.now();
    DateTime todayDate = DateTime(today.year, today.month, today.day);

    // * Initialize variables for counting consecutive days and the previous date
    int consecutiveDays = 0;
    DateTime previousDate = todayDate;

    // * Check each date going backwards until we reach a date without an entry
    while (entryDates.contains(previousDate)) {
      consecutiveDays++;
      previousDate = previousDate.subtract(const Duration(days: 1));
    }

    AppData initialData = appData.value;
    initialData.streak = consecutiveDays;
    AppDataController().updateData(initialData);
    return;
  }

  /// The function `compileJournalEntries` compiles journal entries based on favorite status, labels,
  /// and addresses into a list of maps with specific titles and search types.
  ///
  /// Returns:
  ///   The `compileJournalEntries` function returns a List of Maps, where each Map contains information
  /// about the compiled journal entries.
  List<Map<String, dynamic>> compileJournalEntries() {
    Map<String, List<String>> favoriteMap = {'favorite': []};
    Map<String, List<String>> labelMap = {};
    Map<String, List<String>> addressMap = {};

    for (var entry in journalEntriesList) {
      // * Compile favorite entries
      if (entry.favorite) {
        favoriteMap['favorite']!.add(entry.id!);
      }

      // * Compile label entries
      if (entry.labels != null) {
        for (var label in entry.labels!) {
          if (!labelMap.containsKey(label)) {
            labelMap[label] = [];
          }
          labelMap[label]!.add(entry.id!);
        }
      }

      // * Compile address entries
      if (entry.address != null && entry.address!.isNotEmpty) {
        if (!addressMap.containsKey(entry.address!)) {
          addressMap[entry.address!] = [];
        }
        addressMap[entry.address!]!.add(entry.id!);
      }
    }

    // * Convert maps to the desired output format
    List<Map<String, dynamic>> compiledList = [];

    if (favoriteMap['favorite']!.isNotEmpty) {
      compiledList.add({
        'title': 'favorite',
        'type': SearchType.favorite,
        'entryId': favoriteMap['favorite'],
      });
    }

    labelMap.forEach((label, entryIds) {
      compiledList.add({
        'title': label,
        'type': SearchType.label,
        'entryId': entryIds,
      });
    });

    addressMap.forEach((address, entryIds) {
      compiledList.add({
        'title': address,
        'type': SearchType.place,
        'entryId': entryIds,
      });
    });

    return compiledList;
  }

  Future<void> updateSecurityState(bool state) async {
    if (state == true) {
      DialogHelper.showLoading('Enabling Security');
      final LocalAuthentication localAuth = LocalAuthentication();
      bool isAuth = false;
      try {
        // * Perform authentication with device-specific techniques
        isAuth = await localAuth.authenticate(
          localizedReason: 'Please authenticate to enable security',
          options: AuthenticationOptions(
            useErrorDialogs: true,
            sensitiveTransaction: true,
            stickyAuth: true,
            biometricOnly: sharedPreferences.getBool('biometricOnly') ?? false,
          ),
        );
        // * Show error if the user doesn't authenticate
        if (!isAuth) {
          DialogHelper.hideLoading();
          DialogHelper.errorSnackBar(
            body: 'Please authenticate to enable app security.',
          );
        } else {
          AppData initialData = appData.value;
          initialData.security = state;
          AppDataController().updateData(initialData);
          await sharedPreferences.setBool('appSecurity', state);
          DialogHelper.hideLoading();
          DialogHelper.successSnackBar(body: 'App security enabled');
        }
        // ignore: unused_catch_clause
      } on PlatformException catch (e) {
        DialogHelper.hideLoading();
        // // * Show error if the user cancels authentication on iOS
        // if (Platform.isIOS && e.message == "Authentication canceled.") {
        // }
        DialogHelper.errorSnackBar(body: 'Unable to enable app security.');
      }
    } else {
      await sharedPreferences.setBool('appSecurity', state);
      AppData initialData = appData.value;
      initialData.security = state;
      AppDataController().updateData(initialData);
    }
    return;
  }

  Future<void> updateUsePatternState(bool state) async {
    if (state == true) {
      if (sharedPreferences.getBool('appSecurity') != true) {
        DialogHelper.errorSnackBar(
          body: 'Please enable app security before using pattern.',
        );
        // return;
      }
      try {
        await sharedPreferences.setBool('biometricOnly', state);
        // ignore: unused_catch_clause
      } on PlatformException catch (e) {
        DialogHelper.errorSnackBar(
          body: 'Unable to enable app security with pattern.',
        );
      }
    } else {
      await sharedPreferences.setBool('biometricOnly', state);
    }
    return;
  }

  Future<void> initializeJournalBox(String userId) async {
    try {
      journalBox = await Hive.openBox<JournalModel>('journal_entries_$userId');
    } catch (e) {
      if (kDebugMode) {
        print('Error initializing journalBox: $e');
      }
      // * Rethrow: swallowing this left `journalBox` uninitialized and the
      // * app crashed later with an unhelpful LateInitializationError.
      Analytics.logError(errorMessage: 'Error initializing journalBox: $e');
      rethrow;
    }
  }

  Future<void> closeJournalBox() async {
    try {
      if (journalBox.isOpen) {
        await journalBox.close();
        if (kDebugMode) {
          print('JournalBox closed!!!');
        }
      }
    } catch (e) {
      if (kDebugMode) {
        print('Error closing journalBox: $e');
      }
    }
  }

  /// The `exportJournal` function exports journal entries either as a PDF file or a zip file containing
  /// JSON data and media files.
  ///
  /// Args:
  ///   exportPDF (bool): The `exportJournal` function is responsible for exporting journal entries
  /// either as a PDF file or a ZIP file containing JSON data and media files. Defaults to false.
  ///
  /// Returns:
  ///   The `exportJournal` function returns a `Future<void>`.
  Future<void> exportJournal({bool exportPDF = false}) async {
    try {
      File? createdFile;
      if (exportPDF) {
        // * Export as pdf
        DialogHelper.hideLoading();
        return;
        // ignore: dead_code
        final pdf = pw.Document();

        // * Add journal entries to the PDF
        for (JournalModel journalEntry in allJournalEntries) {
          pdf.addPage(
            pw.Page(
              build: (pw.Context context) {
                return pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Journal Entry ID: ${journalEntry.id}'),
                    pw.Text('Content: ${journalEntry.json ?? ""}'),
                    pw.Text(
                      'Images: ${journalEntry.images?.join(", ") ?? "None"}',
                    ),
                    pw.Text(
                      'Videos: ${journalEntry.videos?.join(", ") ?? "None"}',
                    ),
                    pw.Text(
                      'Audio: ${journalEntry.audio?.join(", ") ?? "None"}',
                    ),
                    pw.Text(
                      'Labels: ${journalEntry.labels?.join(", ") ?? "None"}',
                    ),
                    pw.Text(
                      'Location: ${journalEntry.latitude}, ${journalEntry.longitude}',
                    ),
                    pw.Text('Address: ${journalEntry.address ?? ""}'),
                    pw.Text('Timestamp: ${journalEntry.timestamp}'),
                    pw.Text('Last Backup: ${journalEntry.lastBackup}'),
                    pw.Text('Favorite: ${journalEntry.favorite}'),
                    pw.Text('Local Changes: ${journalEntry.localChanges}'),
                    pw.SizedBox(height: 20),
                  ],
                );
              },
            ),
          );
        }

        // * Get the directory to save the file
        Directory directory = await getApplicationDocumentsDirectory();
        String pdfFilePath = '${directory.path}/journal_entries.pdf';

        // * Write the PDF to a file
        createdFile = File(pdfFilePath);
        await createdFile.writeAsBytes(await pdf.save());
      } else {
        File? jsonFile;
        // * Convert the journal entries to a list of maps
        List<Map<String, dynamic>> journalEntries = allJournalEntries
            .map((journalEntry) => journalEntry.toJson())
            .toList();

        // * Encode the list to JSON
        String jsonString = jsonEncode(journalEntries);

        // * Create a JSON file
        Directory directory = await getApplicationDocumentsDirectory();
        String path = '${directory.path}/journal_entries.json';

        // * Write the JSON string to the file
        jsonFile = File(path);
        await jsonFile.writeAsString(jsonString);

        // * Create a zip encoder
        final encoder = ZipFileEncoder();
        final now = DateTime.now();
        final formattedDate =
            '${now.day.toString().padLeft(2, '0')}-${now.month.toString().padLeft(2, '0')}-${now.year}';
        String zipFilePath =
            '${directory.path}/chirp_journal_entries_$formattedDate.zip';
        encoder.create(zipFilePath);
        await encoder.addFile(jsonFile);
        // * Its own file: journal_entries.json stays a list older versions
        // * can import.
        final letGoFile = File('${directory.path}/$letGoExportName');
        await letGoFile.writeAsString(letGoExportJson(LetGoLog.instance.times));
        await encoder.addFile(letGoFile, letGoExportName);
        Directory? mediaDirectory;
        if (appData.value.directory != null) {
          mediaDirectory = Directory(appData.value.directory!);
        }
        if (mediaDirectory != null) {
          mediaDirectory = Directory('${mediaDirectory.path}/media');
          if (await mediaDirectory.exists()) {
            // * Add files one by one so cached calendar thumbnails
            // * (`*_150_resized.png`) stay out of the export.
            final String mediaParent = mediaDirectory.parent.path;
            await for (final entity in mediaDirectory.list(recursive: true)) {
              if (entity is! File || isDerivedThumbnail(entity.path)) continue;
              final String zipName = entity.path
                  .substring(mediaParent.length + 1)
                  .replaceAll(Platform.pathSeparator, '/');
              await encoder.addFile(entity, zipName);
            }
          }
        }

        encoder.closeSync();

        // * Assign the created zip file to createdFile
        createdFile = File(zipFilePath);
      }
      if (createdFile.existsSync()) {
        File? file;
        Directory? directory;
        final DateTime now = DateTime.now();
        final String fileName =
            'Chirp-Journal-entries-${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
        try {
          if (Platform.isIOS) {
            directory = await getApplicationDocumentsDirectory(); // * for iOS
          } else {
            directory = Directory(
              '/storage/emulated/0/Download',
            ); // * for android
            if (!await directory.exists()) {
              directory = (await getExternalStorageDirectory())!;
            }
          }
          bool hasExisted = await directory.exists();
          if (!hasExisted) {
            directory.create(recursive: true);
          }
          if (kDebugMode) {
            print('Download directory: ${directory.path}');
          }
          file = File(
            "${directory.path}${Platform.pathSeparator}$fileName.${exportPDF ? 'pdf' : 'zip'}",
          );
          if (!file.existsSync()) {
            await file.create(recursive: true);
          }
          if (kDebugMode) {
            print('Export file: ${file.path}');
          }
          // * Copy on disk; reading a large export into memory can crash.
          await createdFile.copy(file.path);
          DialogHelper.hideLoading();
          DialogHelper.successSnackBar(body: 'Entries exported successfully');
          Analytics.logExportJournal(
            exportType: exportPDF
                ? JournalExportType.pdf
                : JournalExportType.zip,
          );
          return;
        } catch (e) {
          DialogHelper.hideLoading();
          DialogHelper.errorSnackBar(
            title: 'Error Saving File',
            body: 'Something went wrong!',
          );
          if (file != null && file.existsSync()) {
            file.deleteSync();
          }
        }
      } else {
        DialogHelper.hideLoading();
        DialogHelper.errorSnackBar(
          title: 'Error Creating File',
          body: 'Something went wrong!',
        );
      }
    } catch (e) {
      if (kDebugMode) {
        print('Error exporting file: $e');
      }
    }
    DialogHelper.hideLoading();
    return;
  }

  /// The `importJournal` function reads and processes a zip file containing journal data, extracting
  /// and converting the data to journal models based on the specified import type in an isolate.
  ///
  /// Args:
  ///   importType (JournalImportType): The `importType` parameter is used to specify the type of
  /// journal import being performed. It is an enum type `JournalImportType` with possible values like
  /// `chirpJournal`, `dayOneJournal`, `diaroJournal`, and `journeyJournal`. Depending on the
  /// `importType`. Defaults to JournalImportType.chirpJournal
  ///
  /// Returns:
  ///   The function `importJournal` returns a `Future<void>`.
  Future<void> importJournal<T>({
    JournalImportType importType = JournalImportType.chirpJournal,
  }) async {
    final String? appDirectory = appData.value.directory;
    if (appDirectory == null || appDirectory.isEmpty) {
      DialogHelper.errorSnackBar(body: 'App Directory not found!');
      return;
    }

    final List<File?> files = await AppFunctions().selectFiles(
      type: FileSelectType.file,
      fileExtensions: ['zip'],
    );
    final File? file = files.isNotEmpty ? files.first : null;
    if (file == null) return;

    final String zipPath = file.path;
    final JournalZipFormat format =
        importType == JournalImportType.dayOneJournal
        ? JournalZipFormat.dayOne
        : JournalZipFormat.chirp;

    DialogHelper.showLoading('Importing .zip file');
    try {
      // * Read and unpack in an isolate, streaming from disk. Only plain
      // * values are captured so the closure can be sent to the isolate.
      final JournalZipImportResult result = await Isolate.run(
        () => processJournalZip(
          zipPath: zipPath,
          appDirectory: appDirectory,
          format: format,
          convertDayOneText: (text) => AppFunctions().markdownToQuillDelta(
            AppFunctions().jsonToMarkdown(text),
          ),
        ),
      );

      if (await LetGoLog.instance.merge(result.letGo) &&
          Get.isRegistered<SyncService>()) {
        SyncService.instance.scheduleSoon();
      }

      final toWrite = entriesToMerge(
        imported: result.entries,
        existing: journalBox.values,
      );

      DialogHelper.hideLoading();
      if (result.entries.isEmpty) {
        DialogHelper.errorSnackBar(body: 'No valid entries found in the file.');
        return;
      }

      await JournalEntriesController.instance.saveEntriesToLocalStorage(
        toWrite,
      );
      // * Media of entries that were skipped (already here) stays unused.
      await JournalEntriesController.instance.deleteUnusedMedia(
        only: result.mediaPaths,
      );
      final alreadyPresent = result.entries.length - toWrite.length;
      DialogHelper.successSnackBar(
        body: [
          'Imported ${toWrite.length} '
              '${toWrite.length == 1 ? 'entry' : 'entries'}',
          if (alreadyPresent > 0) '$alreadyPresent already in your journal',
          if (result.skippedEntries > 0)
            '${result.skippedEntries} could not be read',
        ].join(' · '),
      );
      Analytics.logImportJournal(journalType: importType);
    } catch (e, stack) {
      if (kDebugMode) {
        print('Error importing entries: $e\n$stack');
      }
      Analytics.logError(errorMessage: 'Error importing entries: $e');
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(
        title: 'Error Importing File',
        body: e is FormatException
            ? 'This file is not a valid journal export.'
            : 'Something went wrong!',
      );
    }
  }

  /// The function `jsonToMarkdown` converts a JSON string containing structured text content into
  /// Markdown format.
  ///
  /// Args:
  ///   jsonString (String): The `jsonToMarkdown` function you provided takes a JSON string as input and
  /// converts it into Markdown format. It parses the JSON content and applies formatting based on the
  /// attributes specified in the JSON.
  ///
  /// Returns:
  ///   The function `jsonToMarkdown` takes a JSON string as input, processes it to convert the content
  /// into Markdown format, and returns the resulting Markdown string.
  String jsonToMarkdown(String jsonString) {
    try {
      // * Attempt to parse the JSON string
      Map<String, dynamic> jsonMap = jsonDecode(jsonString);
      List<dynamic> contents = jsonMap['contents'];
      String markdown = '';

      for (var content in contents) {
        if (content.containsKey('text')) {
          String text = content['text'].trim();
          if (content.containsKey('attributes')) {
            Map<String, dynamic> attributes = content['attributes'];
            if (attributes.containsKey('bold')) {
              text = '**$text**';
            }
            if (attributes.containsKey('italic')) {
              text = '*$text*';
            }
            if (attributes.containsKey('line')) {
              Map<String, dynamic> line = attributes['line'];
              if (line.containsKey('header')) {
                int headerLevel = line['header'];
                text = '${'#' * headerLevel} $text';
              }
              if (line.containsKey('listStyle')) {
                String listStyle = line['listStyle'];
                if (listStyle == 'bulleted') {
                  text = '- $text';
                } else if (listStyle == 'numbered') {
                  text = '1. $text';
                } else if (listStyle == 'checkbox') {
                  if (line['checked'] == true) {
                    text = '- [*] $text';
                  } else {
                    text = '- [ ] $text';
                  }
                }
              }
              if (line.containsKey('quote')) {
                text = '> $text';
              }
              if (line.containsKey('codeBlock')) {
                text = '```\n$text\n```';
              }
            }
            if (attributes.containsKey('inlineCode')) {
              text = '`$text`';
            }
            if (attributes.containsKey('linkURL')) {
              String linkURL = attributes['linkURL'];
              text = '[$text]($linkURL)';
            }
          }
          markdown += '$text\n';
        }
      }
      return markdown;
    } catch (e) {
      if (kDebugMode) {
        print('Error parsing JSON: $e');
      }
      Analytics.logError(
        errorMessage: 'Error parsing JSON (jsonToMarkdown): $e',
      );
      // * If parsing fails, treat the input as plain text
      return jsonString.trim();
    }
  }

  /// The function `markdownToQuillDelta` converts Markdown text to Quill Delta format and returns the
  /// result as a JSON string.
  ///
  /// Args:
  ///   markdown (String): The `markdownToQuillDelta` function takes a Markdown string as input and
  /// converts it into a Quill Delta JSON format. The function first configures a Markdown parser, then
  /// uses a converter to convert the Markdown string into a Delta object.
  ///
  /// Returns:
  ///   A JSON-encoded Quill Delta object representing the converted markdown content.
  String markdownToQuillDelta(String markdown) {
    if (markdown.isEmpty) {
      return jsonEncode(
        emptyQuillOps,
      ); // * Empty Quill delta (must be a non-empty list)
    }
    // * Configure the markdown parser
    final mdDocument = md.Document(encodeHtml: false);
    final mdToDelta = MarkdownToDelta(markdownDocument: mdDocument);

    final delta = mdToDelta.convert(markdown);
    final jsonString = jsonEncode(delta.toJson());
    return jsonString;
  }

  /// The function `saveMediaToGallery` saves a media file to the device's gallery after requesting
  /// necessary permissions based on the file type and OS version.
  ///
  /// Args:
  ///   filePath (String): The `filePath` parameter in the `saveMediaToGallery` function represents the
  /// path to the media file that you want to save to the gallery. It should be a valid file path
  /// pointing to an image or video file on the device's storage.
  ///
  /// Returns:
  ///   The `saveMediaToGallery` function returns a `Future<void>`.
  Future<void> saveMediaToGallery(String filePath) async {
    final File file = File(filePath);

    if (!await file.exists()) {
      if (kDebugMode) {
        print('File does not exist');
      }
      return;
    }

    // * Request permission
    int osVersion = int.parse(clientInformation!.osVersion);
    List<Permission> permissions = [];
    if (!Platform.isIOS) {
      if (osVersion < 13) {
        permissions.add(Permission.storage);
      } else {
        // permissions.add(Permission.storage);
        // permissions.add(Permission.manageExternalStorage);
      }
    } else {
      permissions.add(Permission.mediaLibrary);
      // permissions.add(Permission.storage);
    }
    if (await AppFunctions().requestPermission(
          permissions: permissions,
          showDialog: true,
        ) ==
        true) {
      final isImage =
          filePath.toLowerCase().endsWith('.jpg') ||
          filePath.toLowerCase().endsWith('.jpeg') ||
          filePath.toLowerCase().endsWith('.png');

      final isVideo =
          filePath.toLowerCase().endsWith('.mp4') ||
          filePath.toLowerCase().endsWith('.mov');

      if (isImage || isVideo) {
        try {
          await FlutterImageGallerySaver.saveFile(filePath);
          if (kDebugMode) {
            print('File saved to gallery');
          }
        } catch (e) {
          if (kDebugMode) {
            print('Failed to save file to gallery: $e');
          }
        }
      } else {
        if (kDebugMode) {
          print('Unsupported file type');
        }
      }
    } else {
      if (kDebugMode) {
        print('Permission denied');
      }
    }
  }

  /// Short side, in pixels, of the one on-disk thumbnail per photo. The home
  /// list, media grid and calendar all share it and scale it down at decode
  /// time with `cacheWidth`, so each photo is only ever decoded once.
  static const int thumbnailSize = 512;

  /// Thumbnail generation decodes a full photo on a native thread pool. Two
  /// at a time keeps scrolling smooth; the plugin's own pool runs 8, which
  /// caused GC storms of 20-30 MB every second.
  static final TaskQueue<File> _thumbnailQueue = TaskQueue<File>(
    maxConcurrent: 2,
  );

  /// Thumbnails known to exist on disk, keyed by original image path, so a
  /// tile scrolled back into view can show its image in the same frame.
  static final Map<String, File> _readyThumbnails = {};

  /// Image paths already handed to [warmThumbnails] this session.
  static final Set<String> _warmedThumbnails = {};
  static bool _legacyThumbnailsCleaned = false;

  String thumbnailPathFor(String imagePath) =>
      '${imagePath}_${thumbnailSize}_resized.jpg';

  /// The thumbnail for [imagePath] if it is already known to be on disk.
  File? readyThumbnail(String imagePath) => _readyThumbnails[imagePath];

  /// Returns the thumbnail for [imagePath], generating it if needed.
  ///
  /// [urgent] requests (a tile on screen) jump ahead of background warming.
  Future<File> thumbnail(String imagePath, {bool urgent = true}) async {
    final ready = _readyThumbnails[imagePath];
    if (ready != null) return ready;

    // * Checked outside the queue so existing thumbnails never wait
    // * behind a decode.
    final thumbnailFile = File(thumbnailPathFor(imagePath));
    if (await thumbnailFile.exists()) {
      return _readyThumbnails[imagePath] = thumbnailFile;
    }

    final created = await _thumbnailQueue.run(
      imagePath,
      () => _createThumbnail(File(imagePath), thumbnailFile),
      urgent: urgent,
    );
    return _readyThumbnails[imagePath] = created;
  }

  /// Drops the cached thumbnail for [imagePath] (call after deleting it).
  void forgetThumbnail(String imagePath) {
    _readyThumbnails.remove(imagePath);
    _warmedThumbnails.remove(imagePath);
  }

  /// Generates missing thumbnails for every local image in [entries] in the
  /// background, so scrolling finds them ready instead of decoding photos.
  ///
  /// Cheap to call on every journal change: images already seen this
  /// session are skipped without touching the disk.
  void warmThumbnails(Iterable<JournalModel> entries) {
    for (final entry in entries) {
      for (final name in entry.images ?? const <String>[]) {
        final path = getFilePath(type: Filetype.image, name: name);
        if (path == null || isRemoteUrl(path)) continue;
        if (!_warmedThumbnails.add(path)) continue;
        thumbnail(path, urgent: false).ignore();
      }
    }
    if (!_legacyThumbnailsCleaned) {
      _legacyThumbnailsCleaned = true;
      _deleteLegacyThumbnails().ignore();
    }
  }

  bool isRemoteUrl(String path) {
    final uri = Uri.tryParse(path);
    return uri != null && uri.hasScheme && uri.host.isNotEmpty;
  }

  /// Removes the PNG thumbnails older builds made at 150/400/600-ish sizes.
  Future<void> _deleteLegacyThumbnails() async {
    final directory = appData.value.directory;
    if (directory == null) return;
    final imagesDir = Directory('$directory/media/images');
    if (!await imagesDir.exists()) return;
    final legacy = RegExp(r'_\d+_resized\.png$');
    await for (final entity in imagesDir.list()) {
      if (entity is File && legacy.hasMatch(entity.path)) {
        await entity.delete().then((_) {}, onError: (_) {});
      }
    }
  }

  Future<File> _createThumbnail(File imageFile, File thumbnailFile) async {
    // * Another caller may have finished it since the check in thumbnail().
    if (await thumbnailFile.exists()) return thumbnailFile;

    final compressedBytes = await FlutterImageCompress.compressWithFile(
      imageFile.absolute.path,
      // * Both bounds = target so the shorter side lands on thumbnailSize.
      // * The plugin's default minHeight (1920) otherwise yields ~1440x1920.
      minWidth: thumbnailSize,
      minHeight: thumbnailSize,
      // * Subsample during decode instead of decoding the full-size original.
      inSampleSize: await _decodeSampleSize(imageFile, thumbnailSize),
      // * JPEG: several times faster to encode and smaller than PNG.
      quality: 85,
      format: CompressFormat.jpeg,
    );

    if (compressedBytes == null) {
      Analytics.logError(errorMessage: 'Failed to compress image');
      throw Exception('Failed to compress image');
    }

    // * Write then rename, so a half-written file never passes the exists()
    // * check above.
    final partial = File('${thumbnailFile.path}.partial');
    await partial.writeAsBytes(compressedBytes, flush: true);
    return partial.rename(thumbnailFile.path);
  }

  /// Reads only the image header to pick a decode sample size. Falls back to 1
  /// (full decode, the old behaviour) for formats the engine can't sniff.
  Future<int> _decodeSampleSize(File imageFile, int target) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    try {
      buffer = await ui.ImmutableBuffer.fromFilePath(imageFile.path);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      return thumbnailSampleSize(descriptor.width, descriptor.height, target);
    } catch (_) {
      return 1;
    } finally {
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  // !
  Color getColor(ColorSchemes scheme) {
    switch (scheme) {
      // case ColorSchemes.green:
      //   return Colors.green;
      case ColorSchemes.red:
        return Colors.red;
      case ColorSchemes.blue:
        return Colors.blue;
      default:
        return Colors.green;
    }
  }

  // !
  ColorSchemes getColorSchemeFromString(String? colorString) {
    switch (colorString) {
      case 'ColorSchemes.green':
        return ColorSchemes.green;
      case 'ColorSchemes.red':
        return ColorSchemes.red;
      case 'ColorSchemes.blue':
        return ColorSchemes.blue;
      default:
        return ColorSchemes.green;
    }
  }

  //! * Function to update lightThemeData with a new color scheme
  ThemeData updateLightThemeData(ColorScheme newColorScheme) {
    return ThemeData(
      fontFamily: GoogleFonts.poppins().fontFamily,
      useMaterial3: true,
      colorScheme: newColorScheme, // Assign the new color scheme
      textTheme: textTheme,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
        },
      ),
    );
  }

  //! * Function to update darkThemeData with a new color scheme
  ThemeData updateDarkThemeData(ColorScheme newColorScheme) {
    return ThemeData(
      fontFamily: GoogleFonts.poppins().fontFamily,
      useMaterial3: true,
      colorScheme: newColorScheme, // Assign the new color scheme
      textTheme: textTheme,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: ZoomPageTransitionsBuilder(),
        },
      ),
    );
  }

  /// The function `determineFileType` categorizes files based on their name and MIME type into image,
  /// video, audio, or document types.
  ///
  /// Args:
  ///   name (String): The `name` parameter typically refers to the name of the file including its
  /// extension. For example, if the file is named "document.pdf", the `name` parameter would be
  /// "document.pdf".
  ///   mime (String): MIME (Multipurpose Internet Mail Extensions) is a standard way of identifying the
  /// type of data that is being sent over the internet. It is a string that specifies the type and
  /// format of the data.
  ///
  /// Returns:
  ///   The function `determineFileType` returns a value of the `Filetype` enum based on the conditions
  /// provided in the code snippet. The possible return values are `Filetype.image`, `Filetype.video`,
  /// `Filetype.audio`, or `Filetype.doc` depending on the file name and MIME type provided as input.
  Filetype determineFileType(String name, String mime) {
    final lowerName = name.toLowerCase();
    final lowerMime = mime.toLowerCase();

    // * Image formats
    const imageExtensions = [
      '.jpg',
      '.jpeg',
      '.png',
      '.gif',
      '.bmp',
      '.webp',
      '.svg',
      '.ico',
      '.tiff',
      '.heic',
      '.heif',
    ];
    const imageMimeTypes = [
      'image/jpeg',
      'image/png',
      'image/gif',
      'image/bmp',
      'image/webp',
      'image/svg+xml',
      'image/x-icon',
      'image/tiff',
      'image/heic',
      'image/heif',
    ];

    // * Video formats
    const videoExtensions = [
      '.mp4',
      '.avi',
      '.mov',
      '.wmv',
      '.flv',
      '.mkv',
      '.webm',
      '.m4v',
      '.3gp',
      '.ogv',
      '.ts',
      '.mts',
      '.m2ts',
    ];
    const videoMimeTypes = [
      'video/mp4',
      'video/quicktime',
      'video/x-msvideo',
      'video/quicktime',
      'video/x-ms-wmv',
      'video/x-flv',
      'video/x-matroska',
      'video/webm',
      'video/x-m4v',
      'video/3gpp',
      'video/ogg',
      'video/mp2t',
      'video/mts',
      'video/m2ts',
    ];

    // * Audio formats
    const audioExtensions = [
      '.mp3',
      '.m4a',
      '.aac',
      '.wav',
      '.flac',
      '.wma',
      '.ogg',
      '.opus',
      '.aiff',
      '.alac',
      '.ape',
    ];
    const audioMimeTypes = [
      'audio/mpeg',
      'audio/mp4',
      'audio/aac',
      'audio/wav',
      'audio/flac',
      'audio/x-ms-wma',
      'audio/ogg',
      'audio/opus',
      'audio/aiff',
      'audio/x-m4a',
      'audio/x-apple-protected-mpeg-a',
      'audio/x-ape',
    ];

    // * Check MIME type first (more reliable)
    if (imageMimeTypes.any((mime) => lowerMime.startsWith(mime))) {
      return Filetype.image;
    }
    if (videoMimeTypes.any((mime) => lowerMime.startsWith(mime))) {
      return Filetype.video;
    }
    if (audioMimeTypes.any((mime) => lowerMime.startsWith(mime))) {
      return Filetype.audio;
    }

    // * Fall back to extension checking
    if (imageExtensions.any((ext) => lowerName.endsWith(ext))) {
      return Filetype.image;
    }
    if (videoExtensions.any((ext) => lowerName.endsWith(ext))) {
      return Filetype.video;
    }
    if (audioExtensions.any((ext) => lowerName.endsWith(ext))) {
      return Filetype.audio;
    }

    // * Default to document type
    return Filetype.doc;
  }

  /// * Helper function to determine MIME type based on file extension
  String getMimeTypeForFile(String fileName) {
    final lowerName = fileName.toLowerCase();

    // * Image MIME types
    if (lowerName.endsWith('.jpg') || lowerName.endsWith('.jpeg')) {
      return 'image/jpeg';
    }
    if (lowerName.endsWith('.png')) {
      return 'image/png';
    }
    if (lowerName.endsWith('.gif')) {
      return 'image/gif';
    }
    if (lowerName.endsWith('.webp')) {
      return 'image/webp';
    }

    // * Video MIME types
    if (lowerName.endsWith('.mp4')) {
      return 'video/mp4';
    }
    if (lowerName.endsWith('.mov')) {
      return 'video/quicktime';
    }
    if (lowerName.endsWith('.avi')) {
      return 'video/x-msvideo';
    }
    if (lowerName.endsWith('.mkv')) {
      return 'video/x-matroska';
    }
    if (lowerName.endsWith('.webm')) {
      return 'video/webm';
    }

    // * Audio MIME types
    if (lowerName.endsWith('.mp3')) {
      return 'audio/mpeg';
    }
    if (lowerName.endsWith('.m4a') || lowerName.endsWith('.aac')) {
      return 'audio/aac';
    }
    if (lowerName.endsWith('.wav')) {
      return 'audio/wav';
    }
    if (lowerName.endsWith('.flac')) {
      return 'audio/flac';
    }
    if (lowerName.endsWith('.ogg')) {
      return 'audio/ogg';
    }

    // * JSON files
    if (lowerName.endsWith('.json')) {
      return 'application/json';
    }

    // * Default to octet-stream for unknown types
    return 'application/octet-stream';
  }
}
