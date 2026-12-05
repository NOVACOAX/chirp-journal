import 'dart:io';

import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:chirp_journal/services/auth.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/form_fields.dart';
import 'package:side_sheet/side_sheet.dart';

class NewGoogleUserWidget extends StatefulWidget {
  final GoogleSignInAccount gUser;

  const NewGoogleUserWidget({super.key, required this.gUser});

  @override
  State<NewGoogleUserWidget> createState() => _NewGoogleUserWidgetState();
}

class _NewGoogleUserWidgetState extends State<NewGoogleUserWidget> {
  final GlobalKey<FormState> _gFormKey = GlobalKey<FormState>();
  final TextEditingController _gNameController = TextEditingController();
  final Rx<File?> _imageFile = Rx<File?>(null);
  String? picUrl;
  String? name;

  @override
  void initState() {
    super.initState();
    picUrl = widget.gUser.photoUrl;
    name = widget.gUser.displayName;
    _gNameController.text = name ?? '';
  }

  @override
  void dispose() {
    _gNameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
              'Create account',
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
                                      child: Image.network(
                                        picUrl!,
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
                    key: _gFormKey,
                    child: Column(
                      children: [
                        userNameFormField(
                          controller: _gNameController,
                          label: 'Username *',
                          initialValue: name,
                        ),
                        const SizedBox(height: 16.0),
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
                  await GoogleSignIn().signOut();
                },
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (_gFormKey.currentState!.validate()) {
                    Auth().registerWithGoogle(
                      gUser: widget.gUser,
                      userName: _gNameController.text,
                      imageFile: _imageFile.value,
                    );
                    Navigator.of(Get.overlayContext!).pop();
                  }
                },
                child: const Text('Continue'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The function `showNewGoogleUserWidget` displays a modal bottom sheet with a widget for a new Google
/// user.
///
/// Args:
///   gUser (GoogleSignInAccount): The `gUser` parameter in the `showNewGoogleUserWidget` function is of
/// type `GoogleSignInAccount` and it is marked as required, meaning that it must be provided when
/// calling the function. This parameter likely represents the Google sign-in account of the user for
/// whom the new Google user
///
/// Returns:
///   The `showNewGoogleUserWidget` function is returning a modal bottom sheet widget that displays the
/// `NewGoogleUserWidget` with the provided `GoogleSignInAccount` object `gUser`.
void showNewGoogleUserWidget({required GoogleSignInAccount gUser}) {
  if (MediaQuery.of(Get.context!).size.width > 600) {
    SideSheet.right(
      context: Get.context!,
      sheetBorderRadius: 16,
      width: 400,
      sheetColor: Get.theme.colorScheme.surface,
      body: NewGoogleUserWidget(gUser: gUser),
    );
  } else {
    showModalBottomSheet(
      context: Get.context!,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => NewGoogleUserWidget(gUser: gUser),
    );
  }
}
