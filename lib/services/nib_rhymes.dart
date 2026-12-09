// Nib's let-go rhymes, written in Nib's voice. Licensed like Nib under
// CC BY-NC-SA 4.0, not the GPL: no commercial use. See NOTICE.md.

import 'dart:math';

/// What Nib says after a rant is let go. Two lines each, kind, and never
/// about what was written.
const List<String> nibLetGoRhymes = [
  "Scrunched it up and let it fly.\nThat one's gone, so let it lie.",
  "Out it went, a paper ball.\nYou don't owe it room at all.",
  'Crumple, toss, and off it goes.\nLighter now? Nib thinks so.',
  "That was heavy, now it's air.\nNothing kept, and nothing there.",
  'Said it all and set it free.\nJust the sky now, you and me.',
  "Tossed away without a trace.\nTake a breath, you've got the space.",
];

/// A random rhyme from [nibLetGoRhymes], never [last].
String pickRhyme({String? last, Random? random}) {
  final options = [
    for (final r in nibLetGoRhymes)
      if (r != last) r,
  ];
  return options[(random ?? Random()).nextInt(options.length)];
}
