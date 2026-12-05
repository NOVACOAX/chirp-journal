import 'package:flutter/material.dart';
import 'package:get/get.dart';

class NotificationScreen extends StatefulWidget {
  const NotificationScreen({super.key});

  @override
  State<NotificationScreen> createState() => _NotificationScreenState();
}

class _NotificationScreenState extends State<NotificationScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      bottomNavigationBar: null,
      appBar: AppBar(
        title: const Text('Notifications'),
        backgroundColor: Get.theme.colorScheme.surfaceContainerHighest,
        elevation: 2,
        leading: IconButton(
          onPressed: () {
            Navigator.of(Get.overlayContext!).pop();
          },
          icon: const Icon(Icons.arrow_back),
          color: Get.theme.colorScheme.onSurfaceVariant,
          iconSize: 30.0,
        ),
        titleSpacing: 5,
      ),
      body: Column(
        children: [
          ListTile(
            title: Text(
              'Receive Notifications',
              style: Get.theme.textTheme.bodyLarge,
            ),
            trailing: Switch.adaptive(value: true, onChanged: (val) {}),
          ),
          const Divider(),
        ],
      ),
    );
  }
}
