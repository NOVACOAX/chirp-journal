import 'package:cached_network_image/cached_network_image.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/services/auth.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/update_user_widget.dart';

class UserScreen extends StatefulWidget {
  const UserScreen({super.key});

  @override
  State<UserScreen> createState() => _UserScreenState();
}

class _UserScreenState extends State<UserScreen> {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  bool passwordProvider = false;
  bool googleProvider = false;
  @override
  Widget build(BuildContext context) {
    for (var provider in _auth.currentUser!.providerData) {
      if (provider.providerId == 'google.com') {
        setState(() {
          googleProvider = true;
        });
      } else if (provider.providerId == 'password') {
        setState(() {
          passwordProvider = true;
        });
      }
    }
    return Scaffold(
      bottomNavigationBar: null,
      appBar: AppBar(
        title: const Text('Account Info'),
        centerTitle: false,
        elevation: 2,
        leading: IconButton(
          onPressed: () {
            Navigator.of(context).maybePop();
          },
          icon: const Icon(Icons.arrow_back),
        ),
        actions: [
          IconButton(
            onPressed: () {
              showUpdateUserWidget();
            },
            icon: const Icon(Icons.edit),
          ),
        ],
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Obx(() {
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20.0),
                child: Center(
                  child: CircleAvatar(
                    backgroundColor: Get.theme.colorScheme.tertiaryContainer,
                    minRadius: 62,
                    maxRadius: 62,
                    foregroundImage: userData.value.displayPicture != null
                        ? CachedNetworkImageProvider(
                                userData.value.displayPicture ??
                                    'https://images.unsplash.com/photo-1591382386627-349b692688ff?q=80&w=574&auto=format&fit=crop&ixlib=rb-4.0.3&ixid=M3wxMjA3fDB8MHxwaG90by1wYWdlfHx8fGVufDB8fHx8fA%3D%3D',
                              )
                              as ImageProvider<Object>
                        : const AssetImage(
                                '.assets/images/erik-jan-leusink---SDX4KWIbA-unsplash.webp',
                              )
                              as ImageProvider<Object>,
                  ),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.account_circle_outlined),
                title: Text('Username', style: Get.theme.textTheme.bodyLarge),
                subtitle: Text(
                  userData.value.userName ?? 'Some Cool Person',
                  style: Get.theme.textTheme.bodyMedium,
                ),
              ),
              ListTile(
                leading: const Icon(Icons.email_outlined),
                title: Text('Email', style: Get.theme.textTheme.bodyLarge),
                subtitle: Text(
                  userData.value.email ?? 'coolperson@people.com',
                  style: Get.theme.textTheme.bodyMedium,
                ),
                trailing: SizedBox(
                  width: 56,
                  child: Row(
                    spacing: 8.0,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      passwordProvider
                          ? const Icon(Icons.password)
                          : const SizedBox(),
                      googleProvider
                          ? const ImageIcon(
                              AssetImage('.assets/images/google.png'),
                            )
                          : const SizedBox(),
                    ],
                  ),
                ),
              ),
              const Divider(),
              InkWell(
                onTap: () {
                  Auth().logOut();
                },
                child: ListTile(
                  leading: const Icon(Icons.logout),
                  title: Text('Sign Out', style: Get.theme.textTheme.bodyLarge),
                ),
              ),
              ListTile(
                leading: const Icon(
                  Icons.delete_forever_outlined,
                  color: Colors.red,
                ),
                title: Text(
                  'Delete Account',
                  style: Get.theme.textTheme.bodyLarge!.copyWith(
                    color: Colors.red,
                  ),
                ),
                onTap: () async {
                  bool prompted = false;
                  await Get.dialog(
                    AlertDialog(
                      title: const Text('Confirm Deletion'),
                      content: const Text(
                        'Are you sure you want to delete your account? All your data will be deleted. This action cannot be undone.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () {
                            Navigator.of(Get.overlayContext!).pop();
                          },
                          child: const Text('Cancel'),
                        ),
                        TextButton(
                          onPressed: () {
                            prompted = true;
                            Navigator.of(Get.overlayContext!).pop();
                          },
                          child: const Text(
                            'Delete',
                            style: TextStyle(color: Colors.red),
                          ),
                        ),
                      ],
                    ),
                  );
                  if (prompted) {
                    bool result = await Auth().accountDeletion();
                    if (result) {
                      DialogHelper.successSnackBar(
                        body: 'Your account has been deleted',
                      );
                      await Future.delayed(const Duration(seconds: 2));
                      Auth().logOut();
                    }
                  }
                },
              ),
            ],
          );
        }),
      ),
    );
  }
}
