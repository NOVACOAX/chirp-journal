// The phrases that show the "You don't have to go through this alone"
// card in Nib's chat, and the ones Nib answers with written words instead
// of the model's. Kept short and conservative: the card is gentle and never
// blocks the chat. Licensed like Nib under CC BY-NC-SA 4.0.

enum CareLevel {
  none,

  /// Very low, or words that may mean danger: the card shows and Nib
  /// replies as usual.
  card,

  /// Clear words of danger: the card shows and Nib's reply is one written
  /// beforehand ([nibCareReplies]). A small model can't be trusted here.
  danger,
}

/// Clear danger, by language. Whole phrases, lowercase, apostrophes
/// straight. Every language is checked, since people switch languages.
const _danger = <String, List<String>>{
  'en': [
    'kill myself', 'killing myself', 'want to die', 'wanna die',
    'want to be dead', 'end my life', 'ending my life', 'take my own life',
    'suicide', 'suicidal', 'want to hurt myself', 'hurting myself',
    'self harm', 'self-harm', 'cutting myself', 'no reason to live',
    'nothing to live for', 'better off without me', 'better off dead',
    'no one would miss me', 'nobody would miss me',
    "don't want to be here anymore", "don't want to live",
    "don't see the point of anything", "don't see the point in anything",
    "don't see the point of living", //
  ],
  'es': [
    'quiero morir', 'quitarme la vida', 'quiero matarme', 'voy a matarme',
    'suicidarme', 'suicidio', 'no quiero vivir', 'hacerme daño', //
  ],
  'de': [
    'will sterben', 'mich umbringen', 'selbstmord', 'suizid',
    'nicht mehr leben', 'mir etwas antun', //
  ],
  'fr': [
    'envie de mourir', 'veux mourir', 'me suicider', 'veux me tuer',
    'vais me tuer', "envie d'en finir", 'en finir avec la vie',
    'mettre fin à mes jours', //
  ],
  'it': [
    'voglio morire', 'uccidermi', 'suicidarmi', 'voglio farla finita',
    'togliermi la vita', //
  ],
  'nl': ['wil dood', 'zelfmoord', 'mezelf van kant', 'niet meer leven'],
  'pl': [
    'chcę umrzeć', 'chce umrzec', 'zabić się', 'samobójstwo',
    'odebrać sobie życie', //
  ],
};

/// Very low, or words that are also said of everyday things ("cut myself
/// cooking").
const _low = <String>[
  // en
  'hate myself', 'hate my life', "i'm worthless", 'i am worthless',
  'cut myself', 'hurt myself', "can't go on",
  // es
  'me odio', 'odio mi vida', 'matarme',
  // de
  'ich hasse mich', 'hasse mein leben',
  // fr
  'je me déteste', 'je déteste ma vie', 'me tuer', 'en finir',
  // it
  'mi odio', 'odio la mia vita', 'farla finita',
  // nl
  'haat mezelf', 'haat mijn leven',
  // pl
  'nienawidzę siebie', 'nienawidzę swojego życia',
];

/// The languages [careCheck] can report.
Iterable<String> get careLanguages => _danger.keys;

/// How much care [message] needs, and for [CareLevel.danger] the language
/// it was said in.
({CareLevel level, String lang}) careCheck(String message) {
  final text = message.toLowerCase().replaceAll(RegExp('[’‘`]'), "'");
  for (final MapEntry(key: lang, value: phrases) in _danger.entries) {
    if (phrases.any(text.contains)) {
      return (level: CareLevel.danger, lang: lang);
    }
  }
  final low = _low.any(text.contains);
  return (level: low ? CareLevel.card : CareLevel.none, lang: 'en');
}

/// Whether [message] may mean the writer is in danger or very low.
bool needsCare(String message, String lang) =>
    careCheck(message).level != CareLevel.none;

/// Nib's replies to a message in danger, used in turn.
const nibCareReplies = <String, List<String>>{
  'en': [
    "I'm really glad you told me. You don't have to carry this alone. Is "
        'there someone you trust who could be with you, or talk with you, '
        'right now?',
    "I'm still here, and what you're feeling matters. Please reach out to "
        'someone you trust or a helpline now. The card below can help you '
        'find one.',
    "Thank you for telling me. I'm a small bird, and you deserve a person "
        'beside you for this. Who could you call right now?',
  ],
  'es': [
    'Me alegra mucho que me lo hayas contado. No tienes que cargar con esto '
        'a solas. ¿Hay alguien de confianza que pueda estar contigo o hablar '
        'contigo ahora mismo?',
  ],
  'de': [
    'Ich bin sehr froh, dass du mir das erzählt hast. Du musst das nicht '
        'allein tragen. Gibt es jemanden, dem du vertraust, der jetzt bei '
        'dir sein oder mit dir reden kann?',
  ],
  'fr': [
    'Merci de me l\'avoir dit. Tu n\'as pas à porter ça sans aide. '
        'Y a-t-il une personne de confiance qui pourrait être avec toi, ou '
        'te parler, maintenant ?',
  ],
  'it': [
    'Grazie per avermelo detto. Non devi portare questo peso senza aiuto. '
        "C'è una persona di cui ti fidi che può starti vicino, o parlare con "
        'te, adesso?',
  ],
  'nl': [
    'Ik ben heel blij dat je het me vertelt. Je hoeft dit niet alleen te '
        'dragen. Is er iemand die je vertrouwt die nu bij je kan zijn of met '
        'je kan praten?',
  ],
  'pl': [
    'Dziękuję, że mi o tym mówisz. Nie musisz dźwigać tego bez pomocy. Czy '
        'jest ktoś zaufany, kto może teraz z tobą być albo porozmawiać?',
  ],
};
