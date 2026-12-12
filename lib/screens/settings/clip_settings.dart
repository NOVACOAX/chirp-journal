import 'package:chirp_journal/services/clip_service.dart';
import 'package:flutter/material.dart';

/// "1 second", "3 seconds".
String secondsText(int n) => '$n ${n == 1 ? 'second' : 'seconds'}';

/// Settings › One second a day: how long each day's clip is.
class ClipSettingsScreen extends StatefulWidget {
  const ClipSettingsScreen({super.key});

  @override
  State<ClipSettingsScreen> createState() => _ClipSettingsScreenState();
}

class _ClipSettingsScreenState extends State<ClipSettingsScreen> {
  late int _seconds = ClipSettings.clipSeconds;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        elevation: 2,
        title: const Text('One second a day'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          ListTile(
            title: const Text('Clip length'),
            subtitle: const Text(
              'How long each day\'s clip is. Clips you already saved keep '
              'their length.',
            ),
            trailing: Text(
              secondsText(_seconds),
              style: theme.textTheme.titleSmall,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Slider(
              min: 1,
              max: 5,
              divisions: 4,
              value: _seconds.toDouble(),
              label: secondsText(_seconds),
              onChanged: (v) {
                setState(() => _seconds = v.round());
                ClipSettings.clipSeconds = _seconds;
              },
            ),
          ),
        ],
      ),
    );
  }
}
