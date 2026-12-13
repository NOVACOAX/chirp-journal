import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/screens/vault/vault_flows.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/widgets/pdf/pdf_options_sheet.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';

class ImportExportScreen extends StatefulWidget {
  const ImportExportScreen({super.key});

  @override
  State<ImportExportScreen> createState() => _ImportExportScreenState();
}

class _ImportExportScreenState extends State<ImportExportScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      bottomNavigationBar: null,
      appBar: AppBar(
        centerTitle: false,
        elevation: 2,
        title: const Text('Import/export'),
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
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 8.0,
                vertical: 12.0,
              ),
              child: Text('Export', style: Get.theme.textTheme.titleMedium),
            ),
            ListTile(
              title: Text(
                'Export Chirp Journal (.zip)',
                style: Get.theme.textTheme.bodyLarge,
              ),
              onTap: () async {
                // * Vault entries go in only if the writer ticks them in,
                // * and only while the vault is open.
                var includeVault = false;
                if (VaultService.instance.isUnlocked) {
                  final answer = await askIncludeVault(context);
                  if (answer == null) return;
                  includeVault = answer;
                }
                DialogHelper.showLoading('Creating .zip file');
                await AppFunctions().exportJournal(includeVault: includeVault);
              },
            ),
            ListTile(
              title: Text(
                'Export as PDF',
                style: Get.theme.textTheme.bodyLarge,
              ),
              onTap: showExportPdfSheet,
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 8.0,
                vertical: 12.0,
              ),
              child: Text('Import', style: Get.theme.textTheme.titleMedium),
            ),
            ListTile(
              title: Text(
                'Import Chirp Journal (.zip)',
                style: Get.theme.textTheme.bodyLarge,
              ),
              onTap: () async {
                await AppFunctions().importJournal(
                  importType: JournalImportType.chirpJournal,
                );
                setState(() {});
              },
            ),
            ListTile(
              title: Text(
                'Import Day One Json (.zip)',
                style: Get.theme.textTheme.bodyLarge,
              ),
              onTap: () async {
                await AppFunctions().importJournal(
                  importType: JournalImportType.dayOneJournal,
                );
                setState(() {});
              },
            ),
            // ListTile(
            //   title: Text(
            //     'Import Journey (.zip)',
            //     style: Get.theme.textTheme.bodyLarge,
            //   ),
            //   onTap: () {
            //     DialogHelper.infoSnackBar(
            //       title: 'Coming Soon',
            //       body: 'This feature is not available yet.',
            //     );
            //   },
            // ),
            // ListTile(
            //   title: Text(
            //     'Import Diaro (.zip)',
            //     style: Get.theme.textTheme.bodyLarge,
            //   ),
            //   onTap: () {
            //     DialogHelper.infoSnackBar(
            //       title: 'Coming Soon',
            //       body: 'This feature is not available yet.',
            //     );
            //   },
            // ),
          ],
        ),
      ),
    );
  }
}
