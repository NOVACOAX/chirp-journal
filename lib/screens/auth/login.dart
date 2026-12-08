import 'package:chirp_journal/screens/settings/sync_settings.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:get/route_manager.dart';
import 'package:chirp_journal/screens/other/feedback.dart';
import 'package:chirp_journal/services/auth.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/widgets/image_button.dart';
import 'package:chirp_journal/widgets/password_reset.dart';
import 'package:chirp_journal/widgets/form_fields.dart';
import 'package:url_launcher/url_launcher.dart';

class Login extends StatefulWidget {
  const Login({super.key});

  @override
  State<Login> createState() => _LoginState();
}

class _LoginState extends State<Login> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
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
          'Login',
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
      body: Center(
        child: LayoutBuilder(
          builder: (context, constraints) {
            var singleChildScrollView = SingleChildScrollView(
              physics: const BouncingScrollPhysics(),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (constraints.maxWidth < 600)
                    Image.asset(
                      Get.isDarkMode
                          ? '.assets/images/chirp_journal_logo.png'
                          : '.assets/images/chirp_journal_logo_dark.png',
                      height: Get.height * 0.2,
                    ),
                  SizedBox(
                    height: constraints.maxWidth < 600
                        ? Get.height * 0.04
                        : Get.height * 0.02,
                  ),
                  Text(
                    'Welcome Back',
                    style: Get.theme.textTheme.displaySmall?.copyWith(
                      color: Get.theme.colorScheme.onSurface,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  SizedBox(
                    height: constraints.maxWidth < 600
                        ? Get.height * 0.02
                        : Get.height * 0.04,
                  ),
                  Form(
                    key: _formKey,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 400),
                      child: SizedBox(
                        width: constraints.maxWidth < 600
                            ? Get.width * 0.9
                            : Get.width * 0.4,
                        child: Column(
                          children: [
                            emailFormField(
                              controller: _emailController,
                              label: 'Email',
                            ),
                            SizedBox(height: Get.height * 0.03),
                            PasswordFormField(
                              controller: _passwordController,
                              label: 'Password',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: EdgeInsets.symmetric(vertical: Get.height * 0.02),
                    child: TextButton(
                      onPressed: () => passwordReset(),
                      child: Text(
                        'Forgot Password',
                        style: Get.theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: Get.theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: () async {
                      if (_formKey.currentState!.validate()) {
                        Auth().loginWithEmailAndPassword(
                          email: _emailController.text,
                          password: _passwordController.text,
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
                      'Login',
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
                        SizedBox(height: Get.height * 0.01),
                      ],
                    ),
                  TextButton.icon(
                    onPressed: () => Get.to(
                      () => const ServerConnectScreen(
                        forAccount: true,
                        startCreating: false,
                      ),
                    ),
                    icon: const Icon(Icons.dns_outlined),
                    label: const Text('Use your own server instead'),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        "Don't have an account?",
                        style: Get.theme.textTheme.bodyLarge?.copyWith(
                          fontWeight: FontWeight.normal,
                          color: Get.theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          Get.offNamed(RouteClass.register);
                        },
                        child: Text(
                          'Register',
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
    );
  }
}
