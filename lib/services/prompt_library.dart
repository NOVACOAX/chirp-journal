// Chirp's writing prompts, written in Nib's voice. Licensed like Nib under
// CC BY-NC-SA 4.0, not the GPL: no commercial use. See NOTICE.md.

/// What a prompt is about. Today's prompt picks topics by recent mood.
enum PromptTopic {
  gratitude('Gratitude'),
  smallJoys('Small joys'),
  comfort('Comfort'),
  noticing('Noticing'),
  curiosity('Curiosity'),
  people('People'),
  savouring('Savouring'),
  lookingAhead('Looking ahead'),
  lookingBack('Looking back');

  const PromptTopic(this.title);

  /// Shown as the section title in the prompt library.
  final String title;
}

/// One writing prompt.
class Prompt {
  const Prompt(this.id, this.topic, this.text);

  /// Stored on entries as `promptId`. Never rename or reuse one.
  final String id;
  final PromptTopic topic;
  final String text;
}

/// Every prompt, grouped by topic. Add new ones at the end of their topic
/// with the next number.
const List<Prompt> prompts = [
  // Gratitude
  Prompt(
    'gratitude-01',
    PromptTopic.gratitude,
    'What is one thing today that you would be sad to lose?',
  ),
  Prompt(
    'gratitude-02',
    PromptTopic.gratitude,
    'Who made today a little easier, even without knowing it?',
  ),
  Prompt(
    'gratitude-03',
    PromptTopic.gratitude,
    'Name three small things that went right today.',
  ),
  Prompt(
    'gratitude-04',
    PromptTopic.gratitude,
    'What is something your body did for you today?',
  ),
  Prompt(
    'gratitude-05',
    PromptTopic.gratitude,
    'Which thing you own would you grab first, and why that one?',
  ),
  Prompt(
    'gratitude-06',
    PromptTopic.gratitude,
    'What is a comfort you used to wish for and now have?',
  ),
  Prompt(
    'gratitude-07',
    PromptTopic.gratitude,
    'Write a short thank-you to someone you will never send it to.',
  ),
  Prompt(
    'gratitude-08',
    PromptTopic.gratitude,
    'What did you eat today that you actually enjoyed?',
  ),
  Prompt(
    'gratitude-09',
    PromptTopic.gratitude,
    'What place are you glad exists?',
  ),
  Prompt(
    'gratitude-10',
    PromptTopic.gratitude,
    'Which skill of yours do you take for granted?',
  ),
  Prompt(
    'gratitude-11',
    PromptTopic.gratitude,
    'What is something kind you did for yourself lately?',
  ),

  // Small joys
  Prompt(
    'small-joys-01',
    PromptTopic.smallJoys,
    'What made you smile today, even a little?',
  ),
  Prompt(
    'small-joys-02',
    PromptTopic.smallJoys,
    'Describe the best sound you heard today.',
  ),
  Prompt(
    'small-joys-03',
    PromptTopic.smallJoys,
    'What shiny little thing caught your eye today?',
  ),
  Prompt(
    'small-joys-04',
    PromptTopic.smallJoys,
    'What was the cosiest moment of your day?',
  ),
  Prompt(
    'small-joys-05',
    PromptTopic.smallJoys,
    'Which song would you play to sum up today?',
  ),
  Prompt(
    'small-joys-06',
    PromptTopic.smallJoys,
    'What is a tiny treat you could give yourself tomorrow?',
  ),
  Prompt(
    'small-joys-07',
    PromptTopic.smallJoys,
    'What did the sky look like today?',
  ),
  Prompt(
    'small-joys-08',
    PromptTopic.smallJoys,
    'What smell would you bottle from this week?',
  ),
  Prompt(
    'small-joys-09',
    PromptTopic.smallJoys,
    'What made you laugh recently? Write it down before it fades.',
  ),
  Prompt(
    'small-joys-10',
    PromptTopic.smallJoys,
    'What is the nicest thing someone said to you lately?',
  ),
  Prompt(
    'small-joys-11',
    PromptTopic.smallJoys,
    'Which animal did you see today, and what was it up to?',
  ),

  // Comfort: gentle, never asks the writer to relive what hurt.
  Prompt(
    'comfort-01',
    PromptTopic.comfort,
    'One for sorrow, two for joy. Write one hard thing. Then find two good ones.',
  ),
  Prompt(
    'comfort-02',
    PromptTopic.comfort,
    'What would you say to a friend who had the day you had?',
  ),
  Prompt(
    'comfort-03',
    PromptTopic.comfort,
    'What is one thing that is still okay right now?',
  ),
  Prompt(
    'comfort-04',
    PromptTopic.comfort,
    'Where do you feel safest? Describe it.',
  ),
  Prompt(
    'comfort-05',
    PromptTopic.comfort,
    'What helped, even a tiny bit, the last time things felt heavy?',
  ),
  Prompt(
    'comfort-06',
    PromptTopic.comfort,
    'What is one small thing you can do for yourself tonight?',
  ),
  Prompt(
    'comfort-07',
    PromptTopic.comfort,
    'Who could you sit with, even in silence?',
  ),
  Prompt(
    'comfort-08',
    PromptTopic.comfort,
    'One for sorrow, two for joy. What two good things can you find today?',
  ),
  Prompt(
    'comfort-09',
    PromptTopic.comfort,
    'What do you need more of this week? What do you need less of?',
  ),
  Prompt(
    'comfort-10',
    PromptTopic.comfort,
    'Name something you got through before that you thought you could not.',
  ),
  Prompt(
    'comfort-11',
    PromptTopic.comfort,
    'Write down three things you can see, hear and feel right now.',
  ),

  // Noticing
  Prompt(
    'noticing-01',
    PromptTopic.noticing,
    'What is one thing you noticed today that others might have missed?',
  ),
  Prompt(
    'noticing-02',
    PromptTopic.noticing,
    'Describe where you are sitting right now in five details.',
  ),
  Prompt(
    'noticing-03',
    PromptTopic.noticing,
    'What changed around you this week, however small?',
  ),
  Prompt(
    'noticing-04',
    PromptTopic.noticing,
    'What did you do on autopilot today? Look at it again.',
  ),
  Prompt(
    'noticing-05',
    PromptTopic.noticing,
    'Which colour kept showing up today?',
  ),
  Prompt(
    'noticing-06',
    PromptTopic.noticing,
    'What did today feel like, if it were weather?',
  ),
  Prompt(
    'noticing-07',
    PromptTopic.noticing,
    'Which part of today took longer than you expected?',
  ),
  Prompt(
    'noticing-08',
    PromptTopic.noticing,
    'What were you thinking about in the shower or on the way somewhere?',
  ),
  Prompt(
    'noticing-09',
    PromptTopic.noticing,
    'What is something ordinary you would miss if you moved away?',
  ),
  Prompt(
    'noticing-10',
    PromptTopic.noticing,
    'How much energy did you have today, and where did it go?',
  ),
  Prompt(
    'noticing-11',
    PromptTopic.noticing,
    'What is on your desk or table right now, and what story does it tell?',
  ),

  // Curiosity
  Prompt(
    'curiosity-01',
    PromptTopic.curiosity,
    'What is a question you have been wondering about lately?',
  ),
  Prompt(
    'curiosity-02',
    PromptTopic.curiosity,
    'What did you learn today, even by accident?',
  ),
  Prompt(
    'curiosity-03',
    PromptTopic.curiosity,
    'If you could spend a day learning anything, what would it be?',
  ),
  Prompt(
    'curiosity-04',
    PromptTopic.curiosity,
    'What is something you changed your mind about?',
  ),
  Prompt(
    'curiosity-05',
    PromptTopic.curiosity,
    'Which object around you has a story you would like to know?',
  ),
  Prompt(
    'curiosity-06',
    PromptTopic.curiosity,
    'What would you try if nobody was watching?',
  ),
  Prompt(
    'curiosity-07',
    PromptTopic.curiosity,
    'What is a word, fact or idea that stuck with you this week?',
  ),
  Prompt(
    'curiosity-08',
    PromptTopic.curiosity,
    'What is something you would like to get better at, just for fun?',
  ),
  Prompt(
    'curiosity-09',
    PromptTopic.curiosity,
    'If today had a title, what would it be?',
  ),
  Prompt(
    'curiosity-10',
    PromptTopic.curiosity,
    'Which place nearby have you never been inside?',
  ),
  Prompt(
    'curiosity-11',
    PromptTopic.curiosity,
    'What would a magpie collect from your day?',
  ),

  // People
  Prompt(
    'people-01',
    PromptTopic.people,
    'Who did you talk to today, and what stayed with you?',
  ),
  Prompt(
    'people-02',
    PromptTopic.people,
    'Who would you like to see more of? What stops you?',
  ),
  Prompt(
    'people-03',
    PromptTopic.people,
    'Describe someone you love doing something ordinary.',
  ),
  Prompt(
    'people-04',
    PromptTopic.people,
    'Who taught you something without meaning to?',
  ),
  Prompt(
    'people-05',
    PromptTopic.people,
    'What is a kind thing a stranger did, today or ever?',
  ),
  Prompt(
    'people-06',
    PromptTopic.people,
    'Who would you call with good news first?',
  ),
  Prompt(
    'people-07',
    PromptTopic.people,
    'What do you appreciate about someone that you have never told them?',
  ),
  Prompt(
    'people-08',
    PromptTopic.people,
    'Who made you laugh most this month?',
  ),
  Prompt(
    'people-09',
    PromptTopic.people,
    'Which friend would you like to message today? What would you say?',
  ),
  Prompt(
    'people-10',
    PromptTopic.people,
    'What is something you and someone close always do together?',
  ),
  Prompt(
    'people-11',
    PromptTopic.people,
    'Who do you feel most like yourself around?',
  ),

  // Savouring
  Prompt(
    'savouring-01',
    PromptTopic.savouring,
    'What was the best part of today? Tell it slowly.',
  ),
  Prompt(
    'savouring-02',
    PromptTopic.savouring,
    'What went well today, and what part did you play in it?',
  ),
  Prompt(
    'savouring-03',
    PromptTopic.savouring,
    'Describe a moment from today you want to remember in ten years.',
  ),
  Prompt(
    'savouring-04',
    PromptTopic.savouring,
    'Who would you like to share today with? Write it to them.',
  ),
  Prompt(
    'savouring-05',
    PromptTopic.savouring,
    'What are you proud of this week?',
  ),
  Prompt(
    'savouring-06',
    PromptTopic.savouring,
    'What did a good moment today look, sound and feel like?',
  ),
  Prompt(
    'savouring-07',
    PromptTopic.savouring,
    'What made today different from an ordinary day?',
  ),
  Prompt(
    'savouring-08',
    PromptTopic.savouring,
    'If today were a photo, what would be in the frame?',
  ),
  Prompt(
    'savouring-09',
    PromptTopic.savouring,
    'What is something good you almost did not notice?',
  ),
  Prompt(
    'savouring-10',
    PromptTopic.savouring,
    'Which little win deserves a celebration?',
  ),
  Prompt(
    'savouring-11',
    PromptTopic.savouring,
    'What would you love to happen again?',
  ),

  // Looking ahead
  Prompt(
    'looking-ahead-01',
    PromptTopic.lookingAhead,
    'What are you looking forward to this week?',
  ),
  Prompt(
    'looking-ahead-02',
    PromptTopic.lookingAhead,
    'What is one thing you want to do before the month ends?',
  ),
  Prompt(
    'looking-ahead-03',
    PromptTopic.lookingAhead,
    'What would make tomorrow a good day?',
  ),
  Prompt(
    'looking-ahead-04',
    PromptTopic.lookingAhead,
    'Write a short note to yourself one year from now.',
  ),
  Prompt(
    'looking-ahead-05',
    PromptTopic.lookingAhead,
    'What is a small adventure you could plan?',
  ),
  Prompt(
    'looking-ahead-06',
    PromptTopic.lookingAhead,
    'Which habit would you like to start, and how could it begin tiny?',
  ),
  Prompt(
    'looking-ahead-07',
    PromptTopic.lookingAhead,
    'What are you saving up for, in money, time or energy?',
  ),
  Prompt(
    'looking-ahead-08',
    PromptTopic.lookingAhead,
    'What would you like more of next season?',
  ),
  Prompt(
    'looking-ahead-09',
    PromptTopic.lookingAhead,
    'Where would you go if you could leave tomorrow?',
  ),
  Prompt(
    'looking-ahead-10',
    PromptTopic.lookingAhead,
    'What is one thing you could do this week that future you would thank you for?',
  ),
  Prompt(
    'looking-ahead-11',
    PromptTopic.lookingAhead,
    'What do you hope people say about you when you are not in the room?',
  ),

  // Looking back
  Prompt(
    'looking-back-01',
    PromptTopic.lookingBack,
    'What did you care about a lot a year ago?',
  ),
  Prompt(
    'looking-back-02',
    PromptTopic.lookingBack,
    'Describe a home you used to live in.',
  ),
  Prompt(
    'looking-back-03',
    PromptTopic.lookingBack,
    'What is a smell that takes you straight back somewhere?',
  ),
  Prompt(
    'looking-back-04',
    PromptTopic.lookingBack,
    'What would your younger self think of your life now?',
  ),
  Prompt(
    'looking-back-05',
    PromptTopic.lookingBack,
    'What is the best piece of advice you were ever given?',
  ),
  Prompt(
    'looking-back-06',
    PromptTopic.lookingBack,
    'Which song reminds you of a particular summer?',
  ),
  Prompt(
    'looking-back-07',
    PromptTopic.lookingBack,
    'What was a turning point you did not notice at the time?',
  ),
  Prompt(
    'looking-back-08',
    PromptTopic.lookingBack,
    'What is a favourite memory with someone you have lost touch with?',
  ),
  Prompt(
    'looking-back-09',
    PromptTopic.lookingBack,
    'What did you used to collect?',
  ),
  Prompt(
    'looking-back-10',
    PromptTopic.lookingBack,
    'How have you changed since the start of this year?',
  ),
  Prompt(
    'looking-back-11',
    PromptTopic.lookingBack,
    'What is a small decision that turned out to matter a lot?',
  ),
];

final Map<String, Prompt> _byId = {for (final p in prompts) p.id: p};

/// The prompt with [id], or null for null or an id this build doesn't know.
Prompt? promptById(String? id) => id == null ? null : _byId[id];
