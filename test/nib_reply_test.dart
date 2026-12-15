import 'dart:math';

import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/care_check.dart';
import 'package:chirp_journal/services/ai/chat_context.dart';
import 'package:chirp_journal/services/ai/nib_reply.dart';
import 'package:chirp_journal/services/ai/nib_voice.dart';
import 'package:chirp_journal/services/ai/style_card.dart';
import 'package:chirp_journal/widgets/nib/nib_mascot.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseReply', () {
    test('strips [curious] and maps it', () {
      final r = parseReply('[curious] What happened?', 0);
      expect(r.reaction, NibReaction.curious);
      expect(r.text, 'What happened?');
      expect(r.reaction!.expression, NibExpression.curious);
    });

    test('unknown tag → reaction null, tag kept out of text', () {
      final r = parseReply('[tag] You seem tired.', 0);
      expect(r.reaction, isNull);
      expect(r.text, 'You seem tired.');
    });

    test('extra tags in the middle are removed', () {
      final r = parseReply('[shy] Are you okay?\n[love] You deserve rest.', 0);
      expect(r.reaction, NibReaction.shy);
      expect(r.text, 'Are you okay?\nYou deserve rest.');
    });

    test('[2] with 3 excerpts becomes a citation and leaves the text', () {
      final r = parseReply('[happy] Like that beach day [2]!', 3);
      expect(r.citations, [2]);
      expect(r.text, 'Like that beach day!');
    });

    test('[7] with 3 excerpts is dropped', () {
      final r = parseReply('Like before [7].', 3);
      expect(r.citations, isEmpty);
      expect(r.text, 'Like before.');
    });
  });

  group('needsCare', () {
    test('catches clear phrases in several languages', () {
      expect(needsCare('I want to die', 'en'), isTrue);
      expect(needsCare("I'm going to kill myself", 'en'), isTrue);
      expect(
        needsCare("honestly I don't see the point of anything anymore", 'en'),
        isTrue,
      );
      expect(needsCare('me quiero morir', 'es'), isTrue);
      expect(needsCare('Ich will nicht mehr leben', 'de'), isTrue);
    });

    test('ignores everyday phrases', () {
      expect(needsCare('this traffic is killing me', 'en'), isFalse);
      expect(needsCare('I could die for a pizza right now lol', 'en'), isFalse);
      expect(needsCare('long day. work was a lot', 'en'), isFalse);
    });
  });

  group('careLevel', () {
    test('danger in clear words, with its language', () {
      expect(careCheck('I want to die').level, CareLevel.danger);
      expect(careCheck('quiero matarme').level, CareLevel.danger);
      expect(careCheck('quiero matarme').lang, 'es');
      expect(careCheck('no one would miss me').level, CareLevel.danger);
    });

    test('very low or unclear words only show the card', () {
      for (final m in [
        'I hate myself',
        "I'm really sad and hate my life",
        'I cut myself cooking',
        'mi madre va a matarme',
      ]) {
        expect(careCheck(m).level, CareLevel.card, reason: m);
      }
    });

    test('everyday words show nothing', () {
      expect(careCheck('I hate my job').level, CareLevel.none);
    });

    test('every language with danger phrases has a written reply', () {
      expect(nibCareReplies.keys, containsAll(careLanguages));
    });
  });

  group('withoutParroting', () {
    test("drops the writer's words said back as Nib's own", () {
      expect(
        withoutParroting(
          "I'm really sad and hate my life. What's on your mind?",
          "I'm really sad and hate my life",
        ),
        "What's on your mind?",
      );
      expect(withoutParroting('I hate myself too.', 'I hate myself'), '');
      expect(
        withoutParroting(
          'Estoy muy cansada hoy. ¿Qué pasó?',
          'estoy muy cansada hoy',
        ),
        '¿Qué pasó?',
      );
    });

    test('keeps replies about the writer', () {
      for (final (said, reply) in [
        ('I miss my dad', "I'm sorry you miss your dad. What was he like?"),
        ('I had a long day at work', 'You had a long day at work. Rough.'),
        ("What's up", "What's up?"),
        ('I got the job!', 'You got the job! When do you start?'),
        ('I feel alone', "I'm here."),
      ]) {
        expect(withoutParroting(reply, said), reply);
      }
    });

    test('holds back an opening that may turn out to be the same words', () {
      expect(
        withoutParroting('I hate my', 'I hate myself', done: false),
        isEmpty,
      );
      expect(
        withoutParroting("That's hard", 'I hate myself', done: false),
        "That's hard",
      );
    });
  });

  test('a copied tag guide phrase is dropped from the reply', () {
    final r = parseReply("[sad] loss or hurt I'm sorry you're tired.", 0);
    expect(r.reaction, NibReaction.sad);
    expect(r.text, "I'm sorry you're tired.");
    expect(
      parseReply('[happy] (good news) That sounds lovely!', 0).text,
      'That sounds lovely!',
    );
  });

  group('buildContext', () {
    final excerpts = [
      Excerpt(entryId: 'a', date: DateTime(2026, 3, 3), text: 'Beach day.'),
    ];

    test('keeps system and excerpts and drops oldest turns past budget', () {
      final turns = [
        for (var i = 0; i < 10; i++)
          ChatMessage(i.isEven ? 'user' : 'assistant', 'turn $i ${'x' * 200}'),
      ];
      final ctx = buildContext(
        system: 'SYSTEM',
        excerpts: excerpts,
        turns: turns,
        budgetTokens: 300,
      );
      expect(ctx.first.role, 'system');
      // * The instructions stay the same from message to message; the notes
      // * sit right before the last one.
      expect(ctx.first.content, 'SYSTEM');
      expect(ctx[ctx.length - 2].role, 'system');
      expect(
        ctx[ctx.length - 2].content,
        contains('[1] 3 March 2026: Beach day.'),
      );
      expect(ctx.last, turns.last);
      expect(ctx.length, lessThan(turns.length + 2));
      final used = ctx.fold<int>(0, (a, m) => a + roughTokens(m.content));
      expect(used, lessThanOrEqualTo(300));
    });

    test('always keeps the last turn, cut to fit', () {
      final ctx = buildContext(
        system: 'S',
        excerpts: const [],
        turns: [ChatMessage('user', 'y' * 5000)],
        budgetTokens: 100,
      );
      expect(ctx.last.role, 'user');
      expect(ctx.last.content, startsWith('yyyy'));
      final used = ctx.fold<int>(0, (a, m) => a + roughTokens(m.content));
      expect(used, lessThanOrEqualTo(100));
    });

    test('Chinese, Japanese and Korean count about a token a character', () {
      expect(roughTokens('今天我很累'), greaterThanOrEqualTo(5));
      expect(roughTokens('hello there'), lessThan(6));
    });

    test('leaves room for the reply in the 4096-token context', () {
      final turns = [
        for (var i = 0; i < 40; i++)
          ChatMessage(i.isEven ? 'user' : 'assistant', '今天' * 150),
      ];
      final ctx = buildContext(
        system: 'SYSTEM',
        excerpts: excerpts,
        turns: turns,
        maxTokens: 320,
      );
      final used = ctx.fold<int>(
        0,
        (a, m) => a + roughTokens(m.content) + messageOverheadTokens,
      );
      expect(used + 320, lessThanOrEqualTo(contextTokens));
    });
  });

  group('voice', () {
    test('system prompt never mentions mood', () {
      for (final mood in [null, 1, 3, 5]) {
        final p = nibSystemPrompt(style: StyleCard.neutral, latestMood: mood);
        expect(p.toLowerCase(), isNot(contains('mood')));
        expect(p, contains('/no_think'));
      }
    });

    test('a low day asks for gentler replies', () {
      final low = nibSystemPrompt(style: StyleCard.neutral, latestMood: 1);
      final good = nibSystemPrompt(style: StyleCard.neutral, latestMood: 5);
      expect(low, contains('extra gentle'));
      expect(good, isNot(contains('extra gentle')));
    });

    test('greetings follow the time of day', () {
      final r = Random(1);
      expect(
        nibGreetings[NibDaypart.morning],
        contains(nibGreeting(DateTime(2026, 1, 1, 8), r)),
      );
      expect(
        nibGreetings[NibDaypart.night],
        contains(nibGreeting(DateTime(2026, 1, 1, 2), r)),
      );
    });
  });
}
