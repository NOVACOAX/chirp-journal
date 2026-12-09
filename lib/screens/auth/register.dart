import 'dart:io';
import 'package:chirp_journal/screens/settings/sync_settings.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/screens/other/feedback.dart';
import 'package:chirp_journal/services/auth.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/image_button.dart';
import 'package:chirp_journal/widgets/form_fields.dart';
import 'package:url_launcher/url_launcher.dart';

class Register extends StatefulWidget {
  const Register({super.key});

  @override
  State<Register> createState() => _RegisterState();
}

class _RegisterState extends State<Register> {
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();
  final _formKey = GlobalKey<FormState>();
  var imageFile = Rx<File?>(null);

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.bottom, SystemUiOverlay.top],
    );

    return Scaffold(
      backgroundColor: Get.theme.colorScheme.surface,
      appBar: AppBar(
        elevation: 0.0,
        scrolledUnderElevation: 0.0,
        backgroundColor: Get.theme.colorScheme.surface,
        leading: IconButton(
          onPressed: () {
            Navigator.of(Get.overlayContext!).pop();
          },
          icon: const Icon(Icons.arrow_back),
          color: Get.theme.colorScheme.onSurfaceVariant,
          iconSize: 40.0,
          splashRadius: 30,
        ),
        title: Text(
          'Registration',
          style: Get.theme.textTheme.headlineLarge?.copyWith(
            color: Get.theme.colorScheme.onSurfaceVariant,
          ),
        ),
        centerTitle: true,
        actions: [
          PopupMenuButton(
            padding: const EdgeInsets.all(6),
            itemBuilder: (BuildContext context) {
              return [
                const PopupMenuItem(value: 'feedback', child: Text('Feedback')),
                const PopupMenuItem(value: 'about', child: Text('About')),
              ];
            },
            onSelected: (value) async {
              if (value == 'feedback') {
                showFeedbackOverlay();
              } else if (value == 'about') {
                Uri url = Uri.parse('https://chirp.magpiethebrand.com/app/');
                if (await canLaunchUrl(url)) {
                  await launchUrl(url);
                } else {
                  DialogHelper.errorSnackBar(body: 'Error Launching URL!');
                }

                // Get.toNamed(RouteClass.info);
              }
            },
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) {
              double imageSize = constraints.maxWidth < 600
                  ? Get.height * 0.14
                  : 110;
              var singleChildScrollView = SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    SizedBox(
                      height: imageSize,
                      width: imageSize,
                      child: Stack(
                        clipBehavior: Clip.none,
                        fit: StackFit.expand,
                        children: [
                          Obx(() {
                            return CircleAvatar(
                              backgroundColor:
                                  Get.theme.colorScheme.primaryContainer,
                              radius: Get.height * 0.07,
                              child: imageFile.value == null
                                  ? Icon(
                                      Icons.person,
                                      color: Get
                                          .theme
                                          .colorScheme
                                          .onPrimaryContainer,
                                      size: constraints.maxWidth < 600
                                          ? Get.height * 0.12
                                          : 80,
                                    )
                                  : ClipRRect(
                                      borderRadius: BorderRadius.circular(200),
                                      child: Image.file(
                                        imageFile.value!,
                                        height: imageSize,
                                        width: imageSize,
                                        fit: BoxFit.fill,
                                      ),
                                    ),
                            );
                          }),
                          Positioned(
                            bottom: 0,
                            right: constraints.maxWidth < 600
                                ? Get.height * -0.05
                                : -35,
                            child: RawMaterialButton(
                              onPressed: () async {
                                var imageFiles = Rx<List<File?>>([]);
                                imageFiles.value = await AppFunctions()
                                    .selectFiles(
                                      type: FileSelectType.image,
                                      lockAspectRatio: true,
                                    );
                                if (imageFiles.value.isNotEmpty) {
                                  imageFile.value = imageFiles.value.first;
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
                    SizedBox(height: Get.height * 0.02),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: Get.width * 0.07,
                        vertical: Get.height * 0.02,
                      ),
                      child: Form(
                        key: _formKey,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 400),
                          child: SizedBox(
                            width: constraints.maxWidth < 600
                                ? Get.width * 0.9
                                : Get.width * 0.4,
                            child: Column(
                              children: [
                                userNameFormField(
                                  controller: _nameController,
                                  label: 'Username *',
                                ),
                                SizedBox(height: Get.height * 0.02),
                                emailFormField(
                                  controller: _emailController,
                                  label: 'Email *',
                                ),
                                SizedBox(height: Get.height * 0.02),
                                PasswordFormField(
                                  controller: _passwordController,
                                  label: 'Password *',
                                ),
                                SizedBox(height: Get.height * 0.02),
                                ConfirmPasswordFormField(
                                  controller: _confirmPasswordController,
                                  password: _passwordController,
                                  label: 'Confirm Password *',
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(height: Get.height * 0.02),
                    FilledButton(
                      onPressed: () async {
                        if (_formKey.currentState!.validate()) {
                          Auth().registerWithEmailAndPassword(
                            email: _emailController.text,
                            password: _passwordController.text.trim(),
                            userName: _nameController.text,
                            imageFile: imageFile.value,
                          );
                        }
                      },
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.symmetric(
                          vertical: constraints.maxWidth < 600
                              ? Get.height * 0.012
                              : 18,
                          horizontal: constraints.maxWidth < 600 ? 100 : 130,
                        ),
                        backgroundColor: Get.theme.colorScheme.primaryContainer,
                      ),
                      child: Text(
                        'Register',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                          color: Get.theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                    ),
                    if (Get.theme.platform != TargetPlatform.iOS)
                      Column(
                        children: [
                          SizedBox(
                            height: constraints.maxWidth < 600
                                ? Get.height * 0.06
                                : Get.height * 0.09,
                            child: Center(
                              child: Text(
                                "OR",
                                style: Get.theme.textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: Get.theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: <Widget>[
                              ImageButton(
                                imageAssetLocation:
                                    '.assets/images/google-signIn.png',
                                width: constraints.maxWidth < 600 ? 160 : 170,
                                onTap: () {
                                  Auth().googleUser();
                                },
                              ),
                            ],
                          ),
                        ],
                      ),
                    TextButton.icon(
                      onPressed: () => Get.to(
                        () => const ServerConnectScreen(
                          forAccount: true,
                          startCreating: true,
                        ),
                      ),
                      icon: const Icon(Icons.dns_outlined),
                      label: const Text('Use your own server instead'),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          "Have an account?",
                          style: Get.theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.normal,
                            color: Get.theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            Get.offNamed(RouteClass.login);
                          },
                          child: Text(
                            'Login',
                            style: Get.theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: Get.theme.colorScheme.secondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );

              if (constraints.maxWidth < 600) {
                return Center(child: singleChildScrollView);
              } else {
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: Get.width * 0.05),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Image.asset(
                        Get.isDarkMode
                            ? '.assets/images/chirp_journal_logo.png'
                            : '.assets/images/chirp_journal_logo_dark.png',
                        width: Get.width * 0.25,
                      ),
                      singleChildScrollView,
                    ],
                  ),
                );
              }
            },
          ),
        ),
      ),
    );
  }
}
