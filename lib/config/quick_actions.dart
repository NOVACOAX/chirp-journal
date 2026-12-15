import 'package:chirp_journal/services/app_actions.dart';
import 'package:quick_actions/quick_actions.dart';

/// Home-screen shortcut types. Each one is handled by [AppActions].
const String quickNewEntry = 'new_entry';
const String quickNewPhotoEntry = 'new_photo_entry';
const String quickNewVideoEntry = 'new_video_entry';
const String quickNewVoiceEntry = 'new_voice_entry';
const String quickNewRant = 'new_rant';
const String quickNewTea = 'new_tea';
const String quickTodaysClip = 'todays_clip';

/// The streak on a widget. Not a shortcut.
const String openStreaks = 'open_streaks';

/// The shortcuts, in the order shown. Launchers show only the first four
/// or five, so Rant and Tea are the ones cut first.
const List<ShortcutItem> quickActionItems = <ShortcutItem>[
  ShortcutItem(type: quickNewEntry, localizedTitle: 'New entry'),
  ShortcutItem(type: quickNewPhotoEntry, localizedTitle: 'Take a photo'),
  ShortcutItem(type: quickNewVideoEntry, localizedTitle: 'Add a video'),
  ShortcutItem(type: quickNewVoiceEntry, localizedTitle: 'Record a voice note'),
  ShortcutItem(type: quickTodaysClip, localizedTitle: "Today's second"),
  ShortcutItem(type: quickNewRant, localizedTitle: 'Rant'),
  ShortcutItem(type: quickNewTea, localizedTitle: 'Tea'),
];

/// Registers the home-screen shortcuts (long-press the app icon).
///
/// No icons yet: the app ships no shortcut icon resources.
void setQuickActions(QuickActions quickActions) {
  quickActions.initialize(AppActions.handle);
  quickActions.setShortcutItems(quickActionItems);
}
