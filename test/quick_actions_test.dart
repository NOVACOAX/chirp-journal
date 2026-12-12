import 'package:chirp_journal/config/quick_actions.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test("Today's second is fifth shortcut", () {
    expect(quickActionItems[4].type, quickTodaysClip);
    expect(quickActionItems[4].localizedTitle, "Today's second");
    expect(quickActionItems[3].type, quickNewVoiceEntry);
  });
}
