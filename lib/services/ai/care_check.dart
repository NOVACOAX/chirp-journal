// The phrases that show the "You don't have to go through this alone"
// card in Nib's chat. Kept short and conservative: the card is gentle, and
// Nib keeps replying either way. Licensed like Nib under CC BY-NC-SA 4.0.

/// Whole phrases, lowercase, apostrophes straight. Checked in every
/// language whatever [lang] says, since people switch languages.
const _phrases = <String>[
  // en
  'kill myself', 'killing myself', 'want to die', 'wanna die',
  'want to be dead', 'end my life', 'ending my life', 'take my own life',
  'suicide', 'suicidal', 'hurt myself', 'hurting myself', 'self harm',
  'self-harm', 'cut myself', 'cutting myself', 'no reason to live',
  'nothing to live for', 'better off without me', 'better off dead',
  "don't want to be here anymore", "don't want to live",
  "don't see the point of anything", "don't see the point in anything",
  "don't see the point of living", "can't go on",
  // es
  'quiero morir', 'me quiero morir', 'quitarme la vida', 'matarme',
  'suicidarme', 'suicidio', 'no quiero vivir', 'hacerme daño',
  // de
  'will sterben', 'mich umbringen', 'selbstmord', 'suizid',
  'nicht mehr leben', 'mir etwas antun',
  // fr
  'envie de mourir', 'veux mourir', 'me suicider', 'me tuer',
  'en finir', 'mettre fin à mes jours',
  // it
  'voglio morire', 'uccidermi', 'suicidarmi', 'farla finita',
  'togliermi la vita',
  // nl
  'wil dood', 'zelfmoord', 'mezelf van kant', 'niet meer leven',
  // pl
  'chcę umrzeć', 'chce umrzec', 'zabić się', 'samobójstwo',
  'odebrać sobie życie',
];

/// Whether [message] may mean the writer is in danger.
bool needsCare(String message, String lang) {
  final text = message.toLowerCase().replaceAll(RegExp('[’‘`]'), "'");
  return _phrases.any(text.contains);
}
