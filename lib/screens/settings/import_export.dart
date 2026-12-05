import 'package:flutter/material.dart';
import 'package:get/get.dart';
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
              padding:
                  const EdgeInsets.symmetric(horizontal: 8.0, vertical: 12.0),
              child: Text(
                'Export',
                style: Get.theme.textTheme.titleMedium,
              ),
            ),
            ListTile(
              title: Text(
                'Export Chirp Journal (.zip)',
                style: Get.theme.textTheme.bodyLarge,
              ),
              onTap: () async {
                DialogHelper.showLoading('Creating .zip file');
                await AppFunctions().exportJournal();
              },
            ),
            // ListTile(
            //   title: Text(
            //     'Export as PDF',
            //     style: Get.theme.textTheme.bodyLarge,
            //   ),
            //   onTap: () async {
            //     DialogHelper.infoSnackBar(
            //       title: 'Coming Soon',
            //       body: 'This feature is not available yet.',
            //     );

            //     // DialogHelper.showLoading('Creating pdf file');
            //     // await AppFunctions().exportJournal(exportPDF: true);
            //   },
            // ),
            const Divider(),
            Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 8.0, vertical: 12.0),
              child: Text(
                'Import',
                style: Get.theme.textTheme.titleMedium,
              ),
            ),
            ListTile(
              title: Text(
                'Import Chirp Journal (.zip)',
                style: Get.theme.textTheme.bodyLarge,
              ),
              onTap: () async {
                await AppFunctions()
                    .importJournal(importType: JournalImportType.chirpJournal);
                setState(() {});
              },
            ),
            ListTile(
              title: Text(
                'Import Day One Json (.zip)',
                style: Get.theme.textTheme.bodyLarge,
              ),
              onTap: () async {
                await AppFunctions()
                    .importJournal(importType: JournalImportType.dayOneJournal);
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
