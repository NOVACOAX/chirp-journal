import 'package:chirp_journal/shared/acknowledgements.dart';
import 'package:chirp_journal/shared/licenses.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class InfoScreen extends StatefulWidget {
  const InfoScreen({super.key});

  @override
  State<InfoScreen> createState() => _InfoScreenState();
}

class _InfoScreenState extends State<InfoScreen> {
  PackageInfo _packageInfo = PackageInfo(
    appName: 'Unknown',
    packageName: 'Unknown',
    version: 'Unknown',
    buildNumber: 'Unknown',
    buildSignature: 'Unknown',
  );

  final List<Map<String, String>> _whatsNew = [
    {
      'version': '2.2.0',
      'date': '2026-03-26',
      'content':
          'Added Google Drive Sync feature for seamless data synchronization across devices. \n> Improved app performance and stability. \n> Various bug fixes and UI enhancements.',
    },
    {
      'version': '2.1.0',
      'date': '2025-04-26',
      'content':
          'Added support for app security and pattern lock. \n> Added support for biometric authentication. \n> Minor bug fixes and performance improvements.',
    },
    {
      'version': '2.0.1',
      'date': '2025-04-22',
      'content':
          'Minor bug fixes and performance improvements. \n> Fixed issue with keyboard overlay. \n> Fixed journal import issue where the current entries would be erased.',
    },
    {
      'version': '2.0.0',
      'date': '2025-04-04',
      'content':
          'Introducing Chirp Journal 2.0.0 with a refreshed design and enhanced journaling features. \n> Enjoy a seamless writing experience with improved performance and responsiveness. \n> Various bugs have been fixed to ensure a smoother and more reliable app experience.',
    },
    {
      'version': '1.0.0',
      'date': '2024-11-04',
      'content':
          'Initial release of Chirp Journal (then called MAgPIE Journal) with basic journaling features.\nBeta testing with enhanced security features. \nEnjoy rich text editing, media attachments, calendar view, and more.',
    },
  ];

  final Acknowledgements _acknowledgements = Acknowledgements();

  @override
  void initState() {
    super.initState();
    _initPackageInfo();
  }

  Future<void> _initPackageInfo() async {
    final info = await PackageInfo.fromPlatform();
    setState(() {
      _packageInfo = info;
    });
  }

  Future<void> _launchUrl(String url) async {
    if (!await launchUrl(Uri.parse(url))) {
      throw Exception('Could not launch $url');
    }
  }

  Widget _buildLinkRow(String title, String url, IconData icon) {
    return ListTile(
      leading: Icon(icon),
      title: Text(title),
      onTap: () => _launchUrl(url),
      trailing: const Icon(Icons.open_in_new),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 16.0),
      child: Text(
        title,
        style: Get.textTheme.titleLarge?.copyWith(
          color: Get.theme.colorScheme.primary,
        ),
      ),
    );
  }

  Widget _buildAboutSection() {
    return ExpansionTile(
      title: const Text('About Chirp Journal'),
      initiallyExpanded: true,
      children: [
        ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('Version'),
          subtitle: Text(
            '${_packageInfo.version} (${_packageInfo.buildNumber})',
          ),
        ),
        _buildLinkRow(
          'Rate the app',
          Theme.of(context).platform == TargetPlatform.iOS
              ? 'https://apps.apple.com/app/id${_packageInfo.packageName}'
              : 'https://play.google.com/store/apps/details?id=${_packageInfo.packageName}',
          Icons.star_rate,
        ),
        _buildLinkRow(
          'Privacy Policy',
          'https://chirp.magpiethebrand.com/app/privacy',
          Icons.privacy_tip,
        ),
        _buildLinkRow(
          'Terms of Service',
          'https://chirp.magpiethebrand.com/app/terms',
          Icons.description,
        ),
        ListTile(
          leading: const Icon(Icons.support_agent),
          title: const Text('Support'),
          subtitle: const Text('Report a problem or ask a question'),
          onTap: () =>
              _launchUrl('https://github.com/NOVACOAX/chirp-journal/issues'),
        ),
      ],
    );
  }

  Widget _buildLegalSection() {
    return ExpansionTile(
      title: const Text('Legal Information'),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionTitle('Licenses'),
        _buildLicenseTile(
          'Flutter',
          'https://github.com/flutter/flutter/blob/master/LICENSE',
        ),
        _buildLicenseTile('Firebase', 'https://firebase.google.com/terms'),
        _buildLicenseTile('Unsplash', 'https://unsplash.com/terms'),
        const Divider(),
        _buildSectionTitle('Open Source Licenses'),
        const Padding(
          padding: EdgeInsets.all(16.0),
          child: Text(
            'Flutter SDK License:\n\n'
            '${LicenseTexts.flutterLicense}'
            '\n\n'
            'Firebase Data Processing Terms:\n\n'
            '${LicenseTexts.firebaseDataProcessingTerms}',
            textAlign: TextAlign.justify,
          ),
        ),
      ],
    );
  }

  ListTile _buildLicenseTile(String title, String url) {
    return ListTile(
      title: Text(title),
      trailing: const Icon(Icons.open_in_new),
      onTap: () => _launchUrl(url),
    );
  }

  Widget _buildWhatsNewSection() {
    return ExpansionTile(
      title: const Text("What's New"),
      children: [
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _whatsNew.length,
            itemBuilder: (context, index) {
              final item = _whatsNew[index];
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(12.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Version ${item['version']}',
                        style: Get.textTheme.titleMedium,
                      ),
                      Text(item['date'] ?? ''),
                      const SizedBox(height: 8),
                      Text(item['content'] ?? ''),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildAcknowledgements() {
    return ExpansionTile(
      title: const Text('Acknowledgements'),
      children: [
        Padding(
          padding: const EdgeInsets.all(16.0),
          child: ListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: _acknowledgements.acknowledgements.length,
            itemBuilder: (context, index) {
              final item = _acknowledgements.acknowledgements[index];
              return Card(
                child: ListTile(
                  title: Text(item['Name'] ?? ''),
                  subtitle: Text(item['link'] ?? ''),
                  trailing: const Icon(Icons.open_in_new),
                  onTap: () => _launchUrl(item['link'] ?? ''),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        title: const Text('About App'),
        elevation: 2,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: ListView(
        children: [
          _buildAboutSection(),
          _buildWhatsNewSection(),
          _buildLegalSection(),
          _buildAcknowledgements(),
        ],
      ),
    );
  }
}
