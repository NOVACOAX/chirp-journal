import 'package:chirp_journal/services/backup_restore.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/shared/variables.dart';

class BackupRestoreScreen extends StatefulWidget {
  const BackupRestoreScreen({super.key});

  @override
  State<BackupRestoreScreen> createState() => _BackupRestoreScreenState();
}

class _BackupRestoreScreenState extends State<BackupRestoreScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      bottomNavigationBar: null,
      appBar: AppBar(
        title: const Text('Backup & Restore'),
        backgroundColor: Get.theme.colorScheme.surfaceContainerHighest,
        elevation: 2,
        leading: IconButton(
          onPressed: () {
            Navigator.of(context).maybePop();
          },
          icon: const Icon(Icons.arrow_back),
          color: Get.theme.colorScheme.onSurfaceVariant,
          iconSize: 30.0,
        ),
        titleSpacing: 5,
      ),
      body: Obx(() {
        return SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          child: Column(
            children: [
              ListTile(
                title: Text(
                  'Backup to Google Drive',
                  style: Get.theme.textTheme.bodyLarge,
                ),
                subtitle: Text(
                  appData.value.backupEmail ?? 'No account linked',
                ),
                trailing: Switch(
                  value: userData.value.driveBackup,
                  onChanged: (value) async {
                    backupEntries(value);
                  },
                ),
              ),
              // ListTile(
              //   title: Text(
              //     'Include Media to Backup',
              //     style: Get.theme.textTheme.bodyLarge,
              //   ),
              //   subtitle: Text(
              //     'May require more storage space and time',
              //     style: Get.theme.textTheme.labelMedium,
              //   ),
              //   trailing: Switch(
              //     value: false,
              //     onChanged: (value) async {},
              //   ),
              // ),
              const Divider(),
              ListTile(
                title: Text('Backup Now', style: Get.theme.textTheme.bodyLarge),
                trailing: IconButton(
                  onPressed: appData.value.performingBackup
                      ? null
                      : () async {
                          bool prompted = false;
                          await Get.dialog(
                            AlertDialog(
                              title: const Text('Confirm Backup'),
                              content: const Text(
                                'Are you sure you want to backup your data? This will OVERWRITE any existing backup.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () {
                                    Navigator.of(context).pop();
                                  },
                                  child: const Text('Cancel'),
                                ),
                                TextButton(
                                  onPressed: () {
                                    prompted = true;
                                    Navigator.of(context).pop();
                                  },
                                  child: const Text(
                                    'Backup',
                                    style: TextStyle(color: Colors.red),
                                  ),
                                ),
                              ],
                            ),
                          );
                          if (prompted) {
                            await requestBackup();
                          }
                        },
                  icon: appData.value.performingBackup
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.backup),
                  color: Get.theme.colorScheme.onSurfaceVariant,
                  iconSize: 28.0,
                ),
              ),
              ListTile(
                title: Text(
                  'Restore from Google Drive',
                  style: Get.theme.textTheme.bodyLarge,
                ),
                trailing: IconButton(
                  onPressed: appData.value.performingRestore
                      ? null
                      : () async {
                          bool prompted = false;
                          await Get.dialog(
                            AlertDialog(
                              title: const Text('Restoring from Backup'),
                              content: const Text(
                                'Please wait while we restore your data from the backup. Do not close the app or update any entries during this process.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () {
                                    Navigator.of(context).pop();
                                  },
                                  child: const Text('Cancel'),
                                ),
                                TextButton(
                                  onPressed: () {
                                    prompted = true;
                                    Navigator.of(context).pop();
                                  },
                                  child: const Text(
                                    'Okay',
                                    style: TextStyle(color: Colors.red),
                                  ),
                                ),
                              ],
                            ),
                          );
                          if (prompted) {
                            await requestRestore();
                          }
                          // DialogHelper.hideLoading();
                        },
                  icon: appData.value.performingRestore
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.restore),
                  color: Get.theme.colorScheme.onSurfaceVariant,
                  iconSize: 28.0,
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}
