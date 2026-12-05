import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class SecurityScreen extends StatefulWidget {
  const SecurityScreen({super.key});

  @override
  State<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends State<SecurityScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      bottomNavigationBar: null,
      appBar: AppBar(
        centerTitle: false,
        elevation: 2,
        title: const Text('Security'),
        leading: IconButton(
          onPressed: () {
            Navigator.of(context).maybePop();
          },
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              title: Text(
                'App security',
                style: Get.theme.textTheme.bodyLarge,
              ),
              trailing: Switch(
                value: sharedPreferences.getBool('appSecurity') ?? false,
                onChanged: (value) async {
                  await AppFunctions().updateSecurityState(value);
                  setState(() {});
                },
              ),
            ),
            ListTile(
              title: Text(
                'Use pattern',
                style: Get.theme.textTheme.bodyLarge,
              ),
              trailing: Switch(
                value: !(sharedPreferences.getBool('biometricOnly') ?? false),
                onChanged: (value) async {
                  await AppFunctions().updateUsePatternState(!value);
                  setState(() {});
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
