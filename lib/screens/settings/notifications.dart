import 'package:chirp_journal/services/notification_planner.dart';
import 'package:chirp_journal/services/notifications.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

class NotificationScreen extends StatefulWidget {
  const NotificationScreen({super.key});

  @override
  State<NotificationScreen> createState() => _NotificationScreenState();
}

class _NotificationScreenState extends State<NotificationScreen> {
  final NotificationService _service = NotificationService.instance;
  late NotificationPrefs _prefs = _service.prefs;

  /// Saves [next]. Turning a type on asks for permission first; if the user
  /// says no, the switch stays off.
  Future<void> _update(NotificationPrefs next, {bool enabling = false}) async {
    if (enabling && !await _service.requestPermission()) {
      DialogHelper.errorSnackBar(
        body:
            'Notifications are turned off for Chirp Journal. '
            'Allow them in your phone settings to use reminders.',
      );
      return;
    }
    setState(() => _prefs = next);
    await _service.savePrefs(next);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: _prefs.dailyHour,
        minute: _prefs.dailyMinute,
      ),
    );
    if (picked == null) return;
    await _update(
      _prefs.copyWith(dailyHour: picked.hour, dailyMinute: picked.minute),
    );
  }

  Future<void> _pickClipTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _prefs.clipHour, minute: _prefs.clipMinute),
    );
    if (picked == null) return;
    await _update(
      _prefs.copyWith(clipHour: picked.hour, clipMinute: picked.minute),
    );
  }

  @override
  Widget build(BuildContext context) {
    final time = TimeOfDay(hour: _prefs.dailyHour, minute: _prefs.dailyMinute);
    final clipTime = TimeOfDay(
      hour: _prefs.clipHour,
      minute: _prefs.clipMinute,
    );
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        elevation: 2,
        title: const Text('Notifications'),
        leading: IconButton(
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back),
        ),
      ),
      body: ListView(
        physics: const BouncingScrollPhysics(),
        children: [
          SwitchListTile(
            secondary: const Icon(Icons.edit_notifications_outlined),
            title: const Text('Daily reminder'),
            subtitle: const Text(
              "A nudge to write. Skipped if you've already written today.",
            ),
            value: _prefs.dailyEnabled,
            onChanged: (value) =>
                _update(_prefs.copyWith(dailyEnabled: value), enabling: value),
          ),
          ListTile(
            enabled: _prefs.dailyEnabled,
            leading: const SizedBox(width: 24),
            title: const Text('Reminder time'),
            trailing: Text(
              time.format(context),
              style: Get.theme.textTheme.titleMedium,
            ),
            onTap: _pickTime,
          ),
          const Divider(),
          SwitchListTile(
            secondary: const Icon(Icons.movie_outlined),
            title: const Text('One second a day reminder'),
            subtitle: const Text(
              "A nudge to catch today's second. Skipped once today has one.",
            ),
            value: _prefs.clipEnabled,
            onChanged: (value) =>
                _update(_prefs.copyWith(clipEnabled: value), enabling: value),
          ),
          if (_prefs.clipEnabled)
            ListTile(
              leading: const SizedBox(width: 24),
              title: const Text('Reminder time'),
              trailing: Text(
                clipTime.format(context),
                style: Get.theme.textTheme.titleMedium,
              ),
              onTap: _pickClipTime,
            ),
          const Divider(),
          SwitchListTile(
            secondary: const Icon(Icons.auto_awesome_outlined),
            title: const Text('Shiny moments from Nib'),
            subtitle: const Text(
              'Now and then, a good day from your journal, at your reminder '
              'time. At most twice a week.',
            ),
            value: _prefs.gratitudeEnabled,
            onChanged: (value) => _update(
              _prefs.copyWith(gratitudeEnabled: value),
              enabling: value,
            ),
          ),
          const Divider(),
          SwitchListTile(
            secondary: const Icon(Icons.history_outlined),
            title: const Text('On This Day'),
            subtitle: const Text(
              'In the morning, when you wrote on the same date in past years.',
            ),
            value: _prefs.onThisDayEnabled,
            onChanged: (value) => _update(
              _prefs.copyWith(onThisDayEnabled: value),
              enabling: value,
            ),
          ),
          const Divider(),
          SwitchListTile(
            secondary: const Icon(Icons.local_fire_department_outlined),
            title: const Text('Streak alert'),
            subtitle: const Text(
              "In the evening, when today's entry is missing and your "
              'streak is 2 days or more.',
            ),
            value: _prefs.streakEnabled,
            onChanged: (value) =>
                _update(_prefs.copyWith(streakEnabled: value), enabling: value),
          ),
        ],
      ),
    );
  }
}
