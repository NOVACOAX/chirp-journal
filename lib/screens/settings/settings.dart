import 'package:chirp_journal/widgets/profile_image.dart';
import 'package:chirp_journal/screens/settings/ai_settings.dart';
import 'package:chirp_journal/screens/settings/clip_settings.dart';
import 'package:chirp_journal/screens/settings/dictation_settings.dart';
import 'package:chirp_journal/screens/settings/location_settings.dart';
import 'package:chirp_journal/screens/settings/sync_settings.dart';
import 'package:chirp_journal/screens/settings/import_export.dart';
import 'package:chirp_journal/screens/settings/info.dart';
import 'package:chirp_journal/screens/settings/appearance.dart';
import 'package:chirp_journal/screens/settings/notifications.dart';
import 'package:chirp_journal/screens/settings/security.dart';
import 'package:chirp_journal/screens/settings/user.dart';
import 'package:chirp_journal/screens/settings/vault_settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/screens/other/feedback.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/widgets/two_pane_scaffold.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:package_info_plus/package_info_plus.dart';

class SettingsWidget extends StatefulWidget {
  final String? selectedPage;
  const SettingsWidget({super.key, this.selectedPage});

  @override
  State<SettingsWidget> createState() => _SettingsWidgetState();
}

class _SettingsWidgetState extends State<SettingsWidget> {
  late RxString selectedPage;
  // RxString selectedPage = ''.obs;

  @override
  void initState() {
    super.initState();
    selectedPage = (widget.selectedPage ?? '').obs;
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.bottom, SystemUiOverlay.top],
    );

    return Scaffold(
      bottomNavigationBar: null,
      // ignore: deprecated_member_use
      body: WillPopScope(
        onWillPop: () async {
          if (selectedPage.value.isNotEmpty) {
            selectedPage.value = '';
            setState(() {});
            return false;
          } else {
            return true;
          }
        },
        child: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              return Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: constraints.maxWidth > 800 ? 12.0 : 0.0,
                ),
                child: Obx(() {
                  return TwoPaneScaffold(
                    mainPane: _mainSettingsPage(
                      constraints,
                      isTwoPane: constraints.maxWidth > 800,
                    ),
                    detailBuilder: (context, clearDetail, twoPaneConstraints) {
                      switch (selectedPage.value) {
                        case 'account':
                          return const UserScreen();
                        case 'security':
                          return const SecurityScreen();
                        case 'vault':
                          return const VaultSettingsScreen();
                        case 'notifications':
                          return const NotificationScreen();
                        case 'appearance':
                          return const AppearanceScreen();
                        case 'location':
                          return const LocationSettingsScreen();
                        case 'clips':
                          return const ClipSettingsScreen();
                        case 'dictation':
                          return const DictationSettingsScreen();
                        case 'ai':
                          return const AiSettingsScreen();
                        case 'backup & restore':
                          return const SyncSettingsScreen();
                        case 'import/export':
                          return const ImportExportScreen();
                        case 'info':
                          return const InfoScreen();
                        default:
                          return Column(
                            children: [
                              AppBar(
                                leading: IconButton(
                                  onPressed: () {
                                    Navigator.of(context).maybePop();
                                  },
                                  icon: const Icon(Icons.arrow_back),
                                ),
                              ),
                              Expanded(
                                child: Container(
                                  color: constraints.maxWidth > 800
                                      ? Get
                                            .theme
                                            .colorScheme
                                            .surfaceContainerHighest
                                            .withValues(alpha: 0.5)
                                      : Get.theme.colorScheme.surface,
                                  child: Center(
                                    child: Text(selectedPage.value),
                                  ),
                                ),
                              ),
                            ],
                          );
                      }
                    },
                    defaultDetailBuilder: (context, clearDetail) {
                      return Center(
                        child: Text(
                          "Settings",
                          style: Get.theme.textTheme.labelLarge!.copyWith(
                            color: Get.theme.colorScheme.outline,
                          ),
                        ),
                      );
                    },
                    showDetail: selectedPage.value.isNotEmpty,
                    setShowDetail: (_) {
                      selectedPage.value = '';
                    },
                  );
                }),
              );
            },
          ),
        ),
      ),
    );
  }

  Column _mainSettingsPage(
    BoxConstraints constraints, {
    bool isTwoPane = false,
  }) {
    return Column(
      children: [
        AppBar(
          title: const Text('Settings'),
          centerTitle: false,
          elevation: 1,
          leading: IconButton(
            onPressed: () {
              Navigator.of(context).maybePop();
            },
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        Expanded(
          child: ClipRRect(
            borderRadius: constraints.maxWidth > 600
                ? BorderRadius.circular(12)
                : BorderRadius.zero,
            child: Container(
              decoration: BoxDecoration(
                color: constraints.maxWidth > 600
                    ? Get.theme.colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.5,
                      )
                    : Get.theme.colorScheme.surface,
              ),
              child: SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: Obx(() {
                  return Column(
                    children: [
                      ListTile(
                        selected: selectedPage.value == 'account',
                        selectedTileColor:
                            Get.theme.colorScheme.secondaryContainer,
                        visualDensity: const VisualDensity(vertical: 3),
                        minVerticalPadding: 12,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16.0),
                        ),
                        onTap: () {
                          selectedPage.value = 'account';
                          setState(() {});
                        },
                        minLeadingWidth: 56,
                        leading: CircleAvatar(
                          backgroundColor:
                              Get.theme.colorScheme.tertiaryContainer,
                          radius: 28,
                          foregroundImage: userData.value.displayPicture != null
                              ? profileImageProvider(
                                  userData.value.displayPicture,
                                )!
                              : const AssetImage(
                                      '.assets/images/erik-jan-leusink---SDX4KWIbA-unsplash.webp',
                                    )
                                    as ImageProvider<Object>,
                        ),
                        trailing: isTwoPane
                            ? null
                            : const Icon(Icons.arrow_right),
                        title: Text(
                          userData.value.userName ?? 'Some Cool Person',
                          style: Get.theme.textTheme.bodyLarge,
                        ),
                        subtitle: Text(
                          userData.value.email ?? 'coolperson@people.com',
                          style: Get.theme.textTheme.bodyMedium,
                        ),
                      ),
                      ListTile(
                        // onTap: () {},
                        selected: selectedPage.value == 'account type',
                        selectedTileColor:
                            Get.theme.colorScheme.secondaryContainer,
                        visualDensity: const VisualDensity(vertical: 3),
                        minVerticalPadding: 12,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16.0),
                        ),
                        leading: const Icon(Icons.military_tech_outlined),
                        title: Text(
                          'Account Type',
                          style: Get.theme.textTheme.bodySmall?.copyWith(
                            color: Get.theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        subtitle: Text(
                          userData.value.role == 'admin'
                              ? 'Top Banana'
                              : userData.value.role == 'premium'
                              ? 'Elite'
                              : 'Freebird',
                          style: Get.theme.textTheme.titleMedium,
                        ),
                      ),
                      const Divider(),
                      // CustomListTile(
                      //   leadingIcon: Icons.palette_outlined,
                      //   title: 'Customize',
                      //   selectedPageValue: 'customize',
                      //   onTap: () {
                      //     selectedPage.value = 'customize';
                      //     setState(() {});
                      //   },
                      //   selectedPage: selectedPage,
                      // ),
                      CustomListTile(
                        leadingIcon: Icons.security,
                        title: 'Security',
                        selectedPageValue: 'security',
                        onTap: () {
                          selectedPage.value = 'security';
                          setState(() {});
                        },
                        selectedPage: selectedPage,
                      ),
                      CustomListTile(
                        leadingIcon: Icons.lock_outline,
                        title: 'Vault',
                        selectedPageValue: 'vault',
                        onTap: () {
                          selectedPage.value = 'vault';
                          setState(() {});
                        },
                        selectedPage: selectedPage,
                      ),
                      CustomListTile(
                        leadingIcon: Icons.palette_outlined,
                        title: 'Appearance',
                        selectedPageValue: 'appearance',
                        onTap: () {
                          selectedPage.value = 'appearance';
                          setState(() {});
                        },
                        selectedPage: selectedPage,
                      ),
                      CustomListTile(
                        leadingIcon: Icons.place_outlined,
                        title: 'Location',
                        selectedPageValue: 'location',
                        onTap: () {
                          selectedPage.value = 'location';
                          setState(() {});
                        },
                        selectedPage: selectedPage,
                      ),
                      CustomListTile(
                        leadingIcon: Icons.movie_outlined,
                        title: 'One second a day',
                        selectedPageValue: 'clips',
                        onTap: () {
                          selectedPage.value = 'clips';
                          setState(() {});
                        },
                        selectedPage: selectedPage,
                      ),
                      CustomListTile(
                        leadingIcon: Icons.auto_awesome_outlined,
                        title: 'On-device AI',
                        selectedPageValue: 'ai',
                        onTap: () {
                          selectedPage.value = 'ai';
                          setState(() {});
                        },
                        selectedPage: selectedPage,
                      ),
                      CustomListTile(
                        leadingIcon: Icons.mic_none,
                        title: 'Dictation',
                        selectedPageValue: 'dictation',
                        onTap: () {
                          selectedPage.value = 'dictation';
                          setState(() {});
                        },
                        selectedPage: selectedPage,
                      ),
                      CustomListTile(
                        leadingIcon: Icons.notifications_outlined,
                        title: 'Notifications',
                        selectedPageValue: 'notifications',
                        onTap: () {
                          selectedPage.value = 'notifications';
                          setState(() {});
                        },
                        selectedPage: selectedPage,
                      ),
                      CustomListTile(
                        leadingIcon: Icons.cloud_sync_outlined,
                        title: 'Sync',
                        selectedPageValue: 'backup & restore',
                        onTap: () {
                          selectedPage.value = 'backup & restore';
                          setState(() {});
                        },
                        selectedPage: selectedPage,
                      ),
                      CustomListTile(
                        leadingIcon: Icons.import_export,
                        title: 'Import/export',
                        selectedPageValue: 'import/export',
                        onTap: () {
                          selectedPage.value = 'import/export';
                          setState(() {});
                        },
                        selectedPage: selectedPage,
                      ),
                      const Divider(),
                      CustomListTile(
                        leadingIcon: Icons.privacy_tip_outlined,
                        trailingIcon: Icons.open_in_new,
                        title: 'Privacy policy',
                        selectedPageValue: 'privacy policy',
                        onTap: () async {
                          Uri url = Uri.parse(
                            'https://chirp.magpiethebrand.com/app/privacy',
                          );
                          if (await canLaunchUrl(url)) {
                            await launchUrl(url);
                          } else {
                            DialogHelper.errorSnackBar(
                              body: 'Error Launching URL!',
                            );
                          }
                        },
                        selectedPage: selectedPage,
                      ),
                      CustomListTile(
                        leadingIcon: Icons.import_contacts_outlined,
                        trailingIcon: Icons.open_in_new,
                        title: 'Terms of service',
                        selectedPageValue: 'terms of service',
                        onTap: () async {
                          Uri url = Uri.parse(
                            'https://chirp.magpiethebrand.com/app/terms',
                          );
                          if (await canLaunchUrl(url)) {
                            await launchUrl(url);
                          } else {
                            DialogHelper.errorSnackBar(
                              body: 'Error Launching URL!',
                            );
                          }
                        },
                        selectedPage: selectedPage,
                      ),
                      CustomListTile(
                        leadingIcon: Icons.feedback_outlined,
                        title: 'Feedback',
                        selectedPageValue: 'feedback',
                        onTap: () {
                          showFeedbackOverlay();
                        },
                        selectedPage: selectedPage,
                      ),
                      CustomListTile(
                        leadingIcon: Icons.info_outline,
                        title: 'Info',
                        selectedPageValue: 'info',
                        onTap: () {
                          selectedPage.value = 'info';
                          setState(() {});
                        },
                        selectedPage: selectedPage,
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 40.0),
                        child: InkWell(
                          onTap: () async {
                            DialogHelper.infoSnackBar(
                              title: 'You\'re awesome 🔥',
                              body: 'Keep dreaming.',
                            );
                            await Future.delayed(const Duration(seconds: 2));
                            Uri url = Uri.parse(
                              'https://chirp.magpiethebrand.com/',
                            );
                            if (await canLaunchUrl(url)) {
                              await launchUrl(url);
                            } else {
                              DialogHelper.errorSnackBar(
                                body: 'Error Launching URL!',
                              );
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(8.0),
                            child: Column(
                              children: [
                                SizedBox(
                                  child: Image.asset(
                                    Get.isDarkMode
                                        ? '.assets/images/chirp_journal_logo_dark.png'
                                        : '.assets/images/chirp_journal_logo.png',
                                    fit: BoxFit.scaleDown,
                                    width: 100,
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    0,
                                    16,
                                    0,
                                    8,
                                  ),
                                  child: Text(
                                    'Chirp Journal',
                                    style: Get.theme.textTheme.displayMedium!
                                        .copyWith(
                                          color: Get
                                              .theme
                                              .colorScheme
                                              .onSurfaceVariant,
                                        ),
                                  ),
                                ),
                                FutureBuilder<PackageInfo>(
                                  future: PackageInfo.fromPlatform(),
                                  builder: (context, snapshot) {
                                    if (snapshot.connectionState ==
                                        ConnectionState.waiting) {
                                      // * Show placeholder while waiting for packageInfo to load
                                      return Text(
                                        'Version -.-.-',
                                        style: Get.theme.textTheme.labelLarge!
                                            .copyWith(
                                              color:
                                                  Get.theme.colorScheme.outline,
                                            ),
                                      );
                                    } else if (snapshot.hasData) {
                                      // * Display version and build number when available
                                      final packageInfo = snapshot.data!;
                                      return Text(
                                        'Version ${packageInfo.version}',
                                        style: Get.theme.textTheme.labelLarge!
                                            .copyWith(
                                              color:
                                                  Get.theme.colorScheme.outline,
                                            ),
                                      );
                                    } else {
                                      // * Handle error state if fetching packageInfo fails
                                      return Text(
                                        'Version unavailable',
                                        style: Get.theme.textTheme.labelLarge!
                                            .copyWith(
                                              color: Get
                                                  .theme
                                                  .colorScheme
                                                  .outlineVariant,
                                            ),
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                }),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class CustomListTile extends StatelessWidget {
  final IconData leadingIcon;
  final IconData? trailingIcon;
  final String title;
  final String selectedPageValue;
  final VoidCallback onTap;
  final RxString selectedPage;

  const CustomListTile({
    super.key,
    required this.leadingIcon,
    required this.title,
    required this.selectedPageValue,
    required this.onTap,
    required this.selectedPage,
    this.trailingIcon,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      selected: selectedPage.value == selectedPageValue,
      selectedTileColor: Get.theme.colorScheme.secondaryContainer,
      visualDensity: const VisualDensity(vertical: 3),
      minVerticalPadding: 12,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16.0)),
      onTap: onTap,
      leading: Icon(
        leadingIcon,
        color: selectedPage.value == selectedPageValue
            ? Get.theme.colorScheme.onSecondaryContainer
            : Get.theme.colorScheme.onSurfaceVariant,
      ),
      trailing: trailingIcon != null
          ? Icon(
              trailingIcon!,
              color: selectedPage.value == selectedPageValue
                  ? Get.theme.colorScheme.onSecondaryContainer
                  : Get.theme.colorScheme.onSurfaceVariant,
            )
          : null,
      title: Text(
        title,
        style: Get.theme.textTheme.bodyLarge?.copyWith(
          color: selectedPage.value == selectedPageValue
              ? Get.theme.colorScheme.onSecondaryContainer
              : Get.theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}
