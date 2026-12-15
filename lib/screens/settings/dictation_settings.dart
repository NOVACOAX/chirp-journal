import 'package:chirp_journal/services/dictation.dart' as d;
import 'package:flutter/material.dart';

/// Settings › Dictation: the language the mic listens for. Lists only the
/// languages the phone can hear offline.
class DictationSettingsScreen extends StatefulWidget {
  const DictationSettingsScreen({super.key, this.dictation});

  /// Defaults to the app's [d.dictation].
  final d.Dictation? dictation;

  @override
  State<DictationSettingsScreen> createState() =>
      _DictationSettingsScreenState();
}

class _DictationSettingsScreenState extends State<DictationSettingsScreen> {
  String? _chosen = d.DictationSettings.locale;
  List<String>? _locales;

  @override
  void initState() {
    super.initState();
    (widget.dictation ?? d.dictation).locales().then((list) {
      if (mounted) setState(() => _locales = list.toSet().toList()..sort());
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locales = _locales;
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        elevation: 2,
        title: const Text('Dictation'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: RadioGroup<String?>(
        groupValue: _chosen,
        onChanged: (tag) {
          setState(() => _chosen = tag);
          d.DictationSettings.locale = tag;
        },
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                'The mic in the editor turns what you say into text on this '
                'phone. Nothing you say is sent anywhere. Choose between the '
                "phone's recognizer and Chirp's in Settings › On-device AI.",
                style: theme.textTheme.bodyMedium,
              ),
            ),
            const RadioListTile<String?>(
              value: null,
              title: Text('Phone language'),
            ),
            if (locales == null)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (locales.isEmpty)
              const ListTile(
                title: Text('No offline languages found on this phone.'),
              )
            else
              for (final tag in locales)
                RadioListTile<String?>(
                  value: tag,
                  title: Text(d.languageLabel(tag)),
                ),
          ],
        ),
      ),
    );
  }
}
