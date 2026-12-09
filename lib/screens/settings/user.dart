import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/widgets/password_dialogs.dart';
import 'package:chirp_journal/widgets/profile_image.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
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
  AccountService get _accounts => AccountService.instance;

  Future<void> _setPassword() async {
    final password = await showSetPasswordDialog(
      message:
          'Then you can sign in with your email and this password too, and '
          'use the same sign-in on your own server. Google sign-in keeps '
          'working.',
    );
    if (password == null) return;
    DialogHelper.showLoading('Setting your password…');
    try {
      await _accounts.setFirebasePassword(password);
      DialogHelper.hideLoading();
      DialogHelper.successSnackBar(body: 'Password set.');
      if (mounted) setState(() {});
    } on AccountException catch (e) {
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(body: e.message);
    }
  }

  /// Moves the account to the linked server and deletes the Chirp
  /// (Firebase) account.
  Future<void> _useOnlyServer() async {
    final session = SyncService.instance.serverSession.value;
    if (session == null || !session.isFor(userData.value.email)) {
      DialogHelper.errorSnackBar(
        body:
            'First connect your server with this email and password: '
            'Settings → Sync → Your server → My Chirp account.',
      );
      return;
    }
    final password = await showPasswordPrompt(
      title: 'Use only ${session.url.host}?',
      message:
          'Your journal and profile move to ${session.url.host} for good, '
          'and your Chirp account is deleted. You will sign in to your '
          'server with the same email and password. Google sign-in, '
          "password reset by email and feedback won't work any more. This "
          "can't be undone.\n\nEnter your password to go ahead.",
      action: 'Move and delete',
      destructive: true,
    );
    if (password == null) return;
    DialogHelper.showLoading('Moving your account…');
    try {
      await _accounts.disconnectFirebase(
        password: password,
        profile: userData.value,
        deleteFirebase: () => Auth().accountDeletion(),
      );
      DialogHelper.hideLoading();
      DialogHelper.successSnackBar(
        body: 'Done. Your account now lives on ${session.url.host}.',
      );
      if (mounted) setState(() {});
    } on AccountException catch (e) {
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(body: e.message);
    }
  }

  Future<void> _deleteServerAccount() async {
    final password = await showPasswordPrompt(
      title: 'Delete your account?',
      message:
          'Deletes your account, journal and media from your server, and '
          'signs you out. Other phones keep their copy. This can\'t be '
          'undone.',
      action: 'Delete',
      destructive: true,
    );
    if (password == null) return;
    DialogHelper.showLoading('Deleting…');
    try {
      await _accounts.deleteServerAccount(password);
      DialogHelper.hideLoading();
      DialogHelper.successSnackBar(body: 'Your account has been deleted');
    } on AccountException catch (e) {
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(body: e.message);
    } catch (e) {
      DialogHelper.hideLoading();
      DialogHelper.errorSnackBar(body: 'Could not delete the account: $e');
    }
  }

  Future<void> _deleteFirebaseAccount() async {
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
            child: const Text('Delete', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (prompted) {
      bool result = await Auth().accountDeletion();
      if (result) {
        DialogHelper.successSnackBar(body: 'Your account has been deleted');
        await Future.delayed(const Duration(seconds: 2));
        Auth().logOut();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isServer = _accounts.isServer;
    final passwordProvider = isServer || _accounts.firebaseHasPassword;
    final googleProvider = !isServer && _accounts.firebaseHasGoogle;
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
          final session = SyncService.instance.serverSession.value;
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
                        ? profileImageProvider(userData.value.displayPicture)!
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
              ListTile(
                leading: Icon(
                  isServer ? Icons.dns_outlined : Icons.cloud_outlined,
                ),
                title: Text(
                  'Account kept by',
                  style: Get.theme.textTheme.bodyLarge,
                ),
                subtitle: Text(
                  isServer
                      ? 'Your own server${session == null ? '' : ', ${session.url.host}'}'
                      : 'Chirp',
                  style: Get.theme.textTheme.bodyMedium,
                ),
              ),
              if (!isServer && !passwordProvider)
                ListTile(
                  leading: const Icon(Icons.password),
                  title: Text(
                    'Set a password',
                    style: Get.theme.textTheme.bodyLarge,
                  ),
                  subtitle: const Text(
                    'Needed to use the same sign-in on your own server.',
                  ),
                  onTap: _setPassword,
                ),
              if (!isServer && passwordProvider)
                ListTile(
                  leading: const Icon(Icons.move_up),
                  title: Text(
                    'Use only my server',
                    style: Get.theme.textTheme.bodyLarge,
                  ),
                  subtitle: const Text(
                    'Move your account to your own server and delete your '
                    'Chirp account.',
                  ),
                  onTap: _useOnlyServer,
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
                onTap: isServer ? _deleteServerAccount : _deleteFirebaseAccount,
              ),
            ],
          );
        }),
      ),
    );
  }
}
