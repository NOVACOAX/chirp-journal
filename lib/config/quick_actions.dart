import 'package:chirp_journal/services/app_actions.dart';
import 'package:quick_actions/quick_actions.dart';

/// Home-screen shortcut types. Each one is handled by [AppActions].
const String quickNewEntry = 'new_entry';
const String quickNewPhotoEntry = 'new_photo_entry';
const String quickNewVideoEntry = 'new_video_entry';
const String quickNewVoiceEntry = 'new_voice_entry';

/// Registers the home-screen shortcuts (long-press the app icon).
///
/// No icons yet: the app ships no shortcut icon resources. They come with the
/// home-screen widgets in Phase 4.
void setQuickActions(QuickActions quickActions) {
  quickActions.initialize(AppActions.handle);
  quickActions.setShortcutItems(const <ShortcutItem>[
    ShortcutItem(type: quickNewEntry, localizedTitle: 'New entry'),
    ShortcutItem(type: quickNewPhotoEntry, localizedTitle: 'Take a photo'),
    ShortcutItem(type: quickNewVideoEntry, localizedTitle: 'Add a video'),
    ShortcutItem(
      type: quickNewVoiceEntry,
      localizedTitle: 'Record a voice note',
    ),
  ]);
}
