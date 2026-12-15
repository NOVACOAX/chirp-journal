import 'dart:io';

import 'package:chirp_journal/widgets/profile_image.dart';
import 'package:chirp_journal/services/account.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/widgets/form_fields.dart';
import 'package:side_sheet/side_sheet.dart';

/// The `UpdateUserWidget` class in Dart is a StatefulWidget used for updating user profile information
/// including `username`, `email`, `password`, and `display picture` with form validation and interactive UI
/// elements.
class UpdateUserWidget extends StatefulWidget {
  final bool logOut;
  const UpdateUserWidget({super.key, this.logOut = false});

  @override
  State<UpdateUserWidget> createState() => _UpdateUserWidgetState();
}

class _UpdateUserWidgetState extends State<UpdateUserWidget> {
  final GlobalKey<FormState> _uFormKey = GlobalKey<FormState>();
  final TextEditingController _uNameController = TextEditingController();
  final TextEditingController _uEmailController = TextEditingController();
  final TextEditingController _oldPasswordController = TextEditingController();
  final TextEditingController _newPasswordController = TextEditingController();

  final Rx<File?> _imageFile = Rx<File?>(null);
  bool isDisplayPictureChanged = false;
  bool passwordProvider = false;
  bool googleProvider = false;
  String? picUrl;
  String? name;
  String? email;

  @override
  void initState() {
    super.initState();
    picUrl = userData.value.displayPicture;
    name = userData.value.userName;
    email = userData.value.email;
    _uNameController.text = name ?? '';
    _uEmailController.text = email ?? '';
  }

  @override
  void dispose() {
    _uNameController.dispose();
    _uEmailController.dispose();
    _oldPasswordController.dispose();
    _newPasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // * Server accounts always have a password, and no Firebase user.
    final accounts = AccountService.instance;
    passwordProvider = accounts.isServer || accounts.firebaseHasPassword;
    googleProvider = accounts.isFirebase && accounts.firebaseHasGoogle;
    return Padding(
      padding: EdgeInsets.only(
        left: 16.0,
        right: 16.0,
        top: 12.0,
        bottom: MediaQuery.of(context).viewInsets.bottom + 12.0,
      ),
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.all(0.0),
            title: Text(
              'Update account',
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
                spacing: 24.0,
                // crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    height: 100,
                    width: 100,
                    child: Stack(
                      clipBehavior: Clip.none,
                      fit: StackFit.expand,
                      children: [
                        Obx(() {
                          return CircleAvatar(
                            backgroundColor:
                                Get.theme.colorScheme.primaryContainer,
                            radius: 50,
                            child: _imageFile.value != null
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(300),
                                    child: Image.file(
                                      _imageFile.value!,
                                      height: 100,
                                      width: 100,
                                      fit: BoxFit.fill,
                                    ),
                                  )
                                : picUrl != null
                                ? ClipRRect(
                                    borderRadius: BorderRadius.circular(300),
                                    child: ClipOval(
                                      child: Image(
                                        image: profileImageProvider(picUrl)!,
                                        errorBuilder: (context, error, _) =>
                                            const Icon(Icons.error),
                                        fit: BoxFit.fill,
                                        height: 100,
                                        width: 100,
                                      ),
                                    ),
                                  )
                                : Icon(
                                    Icons.person,
                                    color: Get
                                        .theme
                                        .colorScheme
                                        .onPrimaryContainer,
                                    size: 80,
                                  ),
                          );
                        }),
                        Positioned(
                          bottom: 0,
                          right: -35,
                          child: RawMaterialButton(
                            onPressed: () async {
                              var imageFiles = Rx<List<File?>>([]);
                              imageFiles.value = await AppFunctions()
                                  .selectFiles(
                                    type: FileSelectType.image,
                                    lockAspectRatio: true,
                                  );
                              if (imageFiles.value.isNotEmpty) {
                                _imageFile.value = imageFiles.value.first;
                                setState(() {
                                  isDisplayPictureChanged = true;
                                });
                              }
                            },
                            elevation: 2.0,
                            fillColor: Get.theme.colorScheme.primaryContainer,
                            padding: const EdgeInsets.all(5.0),
                            shape: const CircleBorder(),
                            child: Icon(
                              Icons.camera_alt_outlined,
                              color: Get.theme.colorScheme.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Form(
                    key: _uFormKey,
                    child: Column(
                      spacing: 16.0,
                      children: [
                        userNameFormField(
                          controller: _uNameController,
                          label: 'Username*',
                        ),
                        // * A server account's email is its username there.
                        if (!accounts.isServer)
                          emailFormField(
                            controller: _uEmailController,
                            label: 'Email*',
                          ),
                        ExpansionTile(
                          title: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                passwordProvider
                                    ? 'Change password'
                                    : 'Set password',
                                style: Get.theme.textTheme.titleSmall,
                              ),
                              const Divider(),
                            ],
                          ),
                          tilePadding: const EdgeInsets.all(0),
                          children: [
                            const SizedBox(height: 16.0),
                            passwordProvider
                                ? PasswordFormField(
                                    controller: _oldPasswordController,
                                    label: googleProvider
                                        ? 'Old Password'
                                        : 'Old Password*',
                                    isEditing: true,
                                  )
                                : const SizedBox(),
                            if (passwordProvider && googleProvider)
                              const Padding(
                                padding: EdgeInsets.only(top: 8.0),
                                child: Text(
                                  "Don't know it? Leave it empty and confirm "
                                  'with Google instead.',
                                ),
                              ),
                            if (passwordProvider) const SizedBox(height: 16.0),
                            PasswordFormField(
                              controller: _newPasswordController,
                              label: passwordProvider
                                  ? 'New Password*'
                                  : 'Set Password',
                              isEditing: true,
                            ),
                            const SizedBox(height: 16.0),
                          ],
                        ),
                      ],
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
              OutlinedButton(
                onPressed: () async {
                  Navigator.of(Get.overlayContext!).pop();
                  if (widget.logOut) {
                    await GoogleSignIn().signOut();
                  }
                },
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () async {
                  if (_uFormKey.currentState!.validate()) {
                    DialogHelper.showLoading();
                    bool res = await AppFunctions().editProfile(
                      userName: _uNameController.text.trim(),
                      email: _uEmailController.text.trim(),
                      displayPicture: _imageFile.value,
                      displayPictureChanged: isDisplayPictureChanged,
                      currentPassword: _oldPasswordController.text.trim(),
                      newPassword: _newPasswordController.text.trim(),
                    );
                    DialogHelper.hideLoading();
                    if (res) {
                      DialogHelper.hideLoading();
                      Navigator.of(Get.overlayContext!).pop();
                      DialogHelper.successSnackBar(
                        top: true,
                        body: 'Profile updated.',
                      );
                    }
                    // * When it fails, the reason is already on screen.
                  }
                },
                child: const Text('Update'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The function `showUpdateUserWidget` displays a modal bottom sheet with an `UpdateUserWidget` inside.
///
/// Returns:
///   The `showUpdateUserWidget` function is returning a modal bottom sheet widget that displays the
/// `UpdateUserWidget`.
void showUpdateUserWidget({bool logOut = false}) {
  if (MediaQuery.of(Get.context!).size.width > 600) {
    SideSheet.right(
      context: Get.context!,
      sheetBorderRadius: 16,
      width: 400,
      sheetColor: Get.theme.colorScheme.surface,
      body: UpdateUserWidget(logOut: logOut),
    );
  } else {
    showModalBottomSheet(
      context: Get.context!,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => UpdateUserWidget(logOut: logOut),
    );
  }
}
