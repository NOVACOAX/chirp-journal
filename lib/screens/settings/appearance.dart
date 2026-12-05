import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';

class AppearanceScreen extends StatefulWidget {
  const AppearanceScreen({super.key});

  @override
  State<AppearanceScreen> createState() => _AppearanceScreenState();
}

class _AppearanceScreenState extends State<AppearanceScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      bottomNavigationBar: null,
      appBar: AppBar(
        title: const Text('Appearance'),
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
      body: ListView(
        children: [
          ListTile(
            title: Text(
              'Dark Mode',
              style: Get.theme.textTheme.bodyLarge,
            ),
            trailing: Switch(
              value: appData.value.isDarkMode,
              onChanged: (value) async {
                AppData initialData = appData.value;
                initialData.isDarkMode = !initialData.isDarkMode;
                await AppDataController().updateTheme(newData: initialData);
                setState(() {});
              },
            ),
          ),
          ExpansionTile(
            title: const Text('Change color scheme'),
            children: ColorSchemes.values.map((scheme) {
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: AppFunctions().getColor(scheme),
                  radius: 10,
                ),
                title: Text(
                  scheme.name.capitalizeFirst!,
                  style: TextStyle(color: Get.theme.colorScheme.onSurface),
                ),
                onTap: () {
                  AppData initialData = appData.value;
                  initialData.colorScheme = scheme.toString();
                  AppDataController().updateTheme(newData: initialData);
                  setState(() {});
                  if (kDebugMode) {
                    print(Get.theme.colorScheme.primary);
                  }
                },
              );
            }).toList(),
          )
        ],
      ),
    );
  }
}
