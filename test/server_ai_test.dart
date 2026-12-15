import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/nib/nib_chat_controller.dart';
import 'package:chirp_journal/screens/settings/ai_settings.dart';
import 'package:chirp_journal/services/ai/ai_downloads.dart';
import 'package:chirp_journal/services/ai/ai_index.dart';
import 'package:chirp_journal/services/ai/ai_indexer.dart';
import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/device_check.dart';
import 'package:chirp_journal/services/ai/model_downloader.dart';
import 'package:chirp_journal/services/ai/nib_memory.dart';
import 'package:chirp_journal/services/ai/personas.dart';
import 'package:chirp_journal/services/ai/server_ai.dart';
import 'package:chirp_journal/services/ai/smart_search.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/sync/server_client.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/ai/ai_opt_in_sheet.dart';
import 'package:chirp_journal/widgets/ai/server_ai_sheet.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'support/fake_ai_backend.dart';
import 'support/fake_ai_server.dart';
import 'support/journal_harness.dart';

const _hi = [ChatMessage('user', 'hi')];

JournalModel _entry(
  String id,
  String text, {
  int privacy = 0,
  int? mood,
  String? address,
}) => JournalModel(
  id: id,
  timestamp: DateTime.now().subtract(const Duration(hours: 1)),
  json: '[{"insert":"$text\\n"}]',
  privacyLevel: privacy,
  mood: mood,
  address: address,
)..updatedAt = DateTime(2026, 1, 2);

void main() {
  // * Real HTTP: flutter_test's fake HttpClient answers 400 to everything.
  setUp(() => HttpOverrides.global = null);

  group('client and consent', () {
    late FakeAiServer server;
    late ServerAi ai;

    setUp(() async {
      AiSettings.useMemoryStore();
      server = await FakeAiServer.start();
      ai = server.ai();
    });
    tearDown(() => server.close());

    test('nothing is sent before the writer agreed', () async {
      await expectLater(ai.chat(_hi, 10).toList(), throwsA(anything));
      await expectLater(ai.embed('a'), throwsA(anything));
      ai.allow(ServerAiUse.nib);
      // * Agreeing to Nib doesn't cover search.
      await expectLater(ai.embed('a'), throwsA(anything));
      expect(server.requests, isEmpty);
    });

    test('consent is for one account on one server', () {
      ServerSession? session = server.session();
      ai = server.ai(session: () => session);
      ai.allow(ServerAiUse.nib);
      expect(ai.allowed(ServerAiUse.nib), isTrue);
      expect(ai.allowed(ServerAiUse.search), isFalse);

      session = server.session(username: 'ANA');
      expect(ai.allowed(ServerAiUse.nib), isTrue);
      session = server.session(username: 'ben');
      expect(ai.allowed(ServerAiUse.nib), isFalse);
      session = server.session(url: Uri.parse('https://other.example'));
      expect(ai.allowed(ServerAiUse.nib), isFalse);
      session = null;
      expect(ai.allowed(ServerAiUse.nib), isFalse);
      expect(ai.host, isNull);
    });

    test('offered only by a server with AI, over a safe connection', () async {
      expect(await ai.offered(), isTrue);
      server.hasAi = false;
      expect(await ai.offered(), isFalse);
      expect(await server.ai(session: () => null).offered(), isFalse);
      final plain = server.session(url: Uri.parse('http://journal.example'));
      expect(await server.ai(session: () => plain).offered(), isFalse);
      await server.close();
      expect(await ai.offered(), isFalse);
    });

    test('puts pieces together however the network cuts them', () async {
      ai.allow(ServerAiUse.nib);
      final all = [
        ...utf8.encode(': .\n\n'),
        for (final e in FakeAiServer.events([
          {'text': 'Grüße 🐦'},
          {'text': ' du'},
          {'done': true},
        ]))
          ...e,
      ];
      server.writes = [
        for (var i = 0; i < all.length; i += 7)
          all.sublist(i, i + 7 > all.length ? all.length : i + 7),
      ];
      expect(await ai.chat(_hi, 10).toList(), ['Grüße 🐦', ' du']);
      final sent = server.requests.single;
      expect(sent.auth, 'Bearer tok');
      expect(jsonDecode(sent.body), {
        'messages': [
          {'role': 'user', 'content': 'hi'},
        ],
        'maxTokens': 10,
      });
    });

    test('a reply that was cut off is an error', () async {
      ai.allow(ServerAiUse.nib);
      server.writes = FakeAiServer.events([
        {'text': 'Hi'},
      ]);
      await expectLater(
        ai.chat(_hi, 10),
        emitsInOrder(['Hi', emitsError(isA<ServerException>())]),
      );
      server.writes = FakeAiServer.events([
        {'error': 'ai_failed'},
      ]);
      await expectLater(
        ai.chat(_hi, 10).toList(),
        throwsA(isA<ServerException>()),
      );
    });

    test('stop ends the reply quietly and hangs up', () async {
      ai.allow(ServerAiUse.nib);
      server
        ..writes = FakeAiServer.events([
          {'text': 'Hi'},
        ])
        ..keepOpen = true;
      final got = <String>[];
      await for (final piece in ai.chat(_hi, 10)) {
        got.add(piece);
        ai.stop();
      }
      expect(got, ['Hi']);
      for (var i = 0; i < 100 && server.hungUp == 0; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(server.hungUp, 1);
    });

    test('waits while the server is busy with the last one', () async {
      ai
        ..allow(ServerAiUse.nib)
        ..allow(ServerAiUse.search);
      server.busy = 2;
      expect((await ai.chat(_hi, 10).toList()).join(), 'Hi there');
      server.busy = 1;
      expect(await ai.embed('a'), hasLength(2));
      server.busy = 9;
      await expectLater(ai.embed('a'), throwsA(isA<ServerException>()));
    });

    test('a very long text is cut to what the server takes', () async {
      ai.allow(ServerAiUse.search);
      await ai.embed('海' * 9000);
      final sent = (jsonDecode(server.requests.single.body) as Map)['texts'];
      expect(((sent as List).single as String).length, ServerAi.maxText);
    });
  });

  group('phone or server', () {
    final h = JournalHarness();
    late FakeAiServer server;
    late ServerAi remote;
    late FakeAiBackend backend;
    late AiIndex index;

    /// Models on this phone.
    var onPhone = <String>{};
    late AiService ai;

    setUp(() async {
      await h.setUp();
      Get.testMode = true;
      AiSettings.useMemoryStore();
      AiSettings.enabled = true;
      server = await FakeAiServer.start();
      remote = ServerAi.instance = server.ai();
      backend = FakeAiBackend();
      onPhone = {};
      ai = AiService.instance = AiService(
        backend: backend,
        modelPath: (id) async => onPhone.contains(id) ? '/m/$id' : null,
      );
      index = AiIndex.instance = AiIndex();
      await index.open('u1');
    });
    tearDown(() async {
      await ai.shutDown();
      await index.close();
      await server.close();
      await h.tearDown();
    });

    void allowAll() => ServerAiUse.values.forEach(remote.allow);

    test('a model on the phone always wins', () async {
      allowAll();
      onPhone = {'chat', 'embed'};
      expect(await ai.chatsOnServer(), isFalse);
      expect(await ai.embedsOnServer(), isFalse);
      await ai.chat(_hi, allowServer: true).drain<void>();
      await ai.embed('query: a');
      expect(server.requests, isEmpty);
    });

    test('only callers that ask may reach the server', () async {
      allowAll();
      expect(
        (await ai.chat(_hi, allowServer: true).toList()).join(),
        'Hi there',
      );
      expect(ai.chatState.value, AiState.ready);
      await expectLater(ai.chat(_hi).toList(), throwsA(isA<AiNotReady>()));
      expect(await extractNames('Coffee with Sarah'), isEmpty);
      expect(server.bodies('/v1/ai/chat'), hasLength(1));
    });

    test('AI off means off, and forgets the consents', () async {
      allowAll();
      AiDownloads.instance = AiDownloads(
        downloader: ModelDownloader(dir: () async => h.dir),
        device: () async => DeviceInfo.unknown,
      );
      await setAiEnabled(false);
      expect(ServerAiUse.values.any(remote.allowed), isFalse);
      await expectLater(
        ai.chat(_hi, allowServer: true).toList(),
        throwsA(isA<AiOff>()),
      );
      expect(await ai.embed('a'), isNull);
      expect(await smartSearchReady(), isFalse);
      expect(server.requests, isEmpty);
    });

    test('a private text never leaves the phone', () async {
      allowAll();
      expect(await ai.embed('passage: secret', private: true), isNull);
      expect(server.requests, isEmpty);
      expect(await ai.embed('passage: fine'), isNotNull);
    });

    test('indexing on the server leaves out the vault', () async {
      allowAll();
      final vaultBox = List<int>.filled(32, 7);
      await index.openVault(vaultBox);
      final open = _entry('v1', 'my secret', privacy: 2);
      await index.putEntry(
        EntryVectors(
          entryId: 'v1',
          updatedAt: open.updatedAt,
          modelId: 'old',
          chunks: [
            Float32List.fromList([1, 0]),
          ],
        ),
        vault: true,
      );
      await AiIndexer(
        ai: ai,
        index: index,
        entries: () => [_entry('e1', 'swam in the sea'), open],
        modelId: () => 'm1',
        ready: () async => true,
        afterPass: () async {},
      ).runNow();

      expect(index.vectorsFor('e1', vault: false), isNotNull);
      // * What the phone worked out before stays.
      expect(index.vectorsFor('v1', vault: true)?.modelId, 'old');
      expect(server.bodies('/v1/ai/embed').join(), contains('swam'));
      expect(server.bodies('/v1/ai/embed').join(), isNot(contains('secret')));
    });

    test('search never sends where a vault entry was', () async {
      allowAll();
      final entries = [
        _entry('e1', 'a', address: 'Diani Beach'),
        _entry('v1', 'b', privacy: 2, address: 'Secret Clinic'),
      ];
      await smartSearch(
        'beach',
        wordHitIds: const {},
        visibleIds: const {'e1', 'v1'},
        entries: () => entries,
      );
      final sent = server.bodies('/v1/ai/embed').join();
      expect(sent, contains('Diani Beach'));
      expect(sent, isNot(contains('Secret Clinic')));
    });

    group('Nib', () {
      late JournalModel past, secret;

      setUp(() async {
        Analytics.debugEvents = (_, _) {};
        allowAll();
        onPhone = {'embed'};
        backend.vectors = (_) => Float32List.fromList([1, 0]);
        past = _entry('e1', 'We swam in the sea', mood: 4);
        secret = _entry('v1', 'my secret grief', privacy: 2, mood: 1)
          ..timestamp = DateTime.now();
        journalEntriesList
          ..clear()
          ..addAll([past, secret]);
        for (final e in [past, secret]) {
          await index.putEntry(
            EntryVectors(
              entryId: e.id!,
              updatedAt: e.updatedAt,
              modelId: 'm',
              chunks: [
                Float32List.fromList([1, 0]),
              ],
            ),
            vault: false,
          );
        }
      });
      tearDown(() {
        Analytics.debugEvents = null;
        journalEntriesList.clear();
      });

      test('recalls no vault entry for the server, open or not', () async {
        JournalModel? find(String id) => id == 'v1' ? secret : past;
        final phone = await recall('sea', lookup: find);
        expect(phone.map((e) => e.entryId), containsAll(['e1', 'v1']));
        final sent = await recall('sea', lookup: find, includeVault: false);
        expect(sent.map((e) => e.entryId), ['e1']);
      });

      test('the mood of a vault entry stays on the phone', () {
        expect(recentMood(), 1);
        expect(recentMood(includeVault: false), 4);
      });

      test('talks through the server, and sends nothing private', () async {
        final c = NibChatController();
        c.warmUp();
        await c.send('I miss the sea');
        expect(c.turns.last.text, 'Hi there');
        expect(c.resting.value, isFalse);
        expect(await c.summarise(), 'Hi there');
        final sent = server.bodies('/v1/ai/chat').toList();
        expect(sent, hasLength(3));
        expect(sent.join(), contains('I miss the sea'));
        expect(sent.join(), isNot(contains('secret')));
        c.onClose();
      });

      test('a danger message is answered here', () async {
        final c = NibChatController();
        await c.send('I want to die');
        expect(c.showCare.value, isTrue);
        expect(server.requests, isEmpty);
        c.onClose();
      });

      test('rests when the server fails, and comes back', () async {
        final c = NibChatController();
        server.status = 503;
        await c.send('hello');
        expect(c.resting.value, isTrue);
        expect(c.generating.value, isFalse);
        server.status = 200;
        await c.send('still there?');
        expect(c.resting.value, isFalse);
        expect(c.turns.last.text, 'Hi there');
        c.onClose();
      });

      test('a talk on the phone never moves to the server', () async {
        onPhone = {'embed', 'chat'};
        final c = NibChatController();
        await c.send('hello');
        onPhone = {'embed'};
        await ai.unloadChat();
        await c.send('and now?');
        expect(c.resting.value, isTrue);
        expect(server.requests, isEmpty);
        c.onClose();
      });
    });
  });

  group('asking', () {
    late Directory dir;
    late _Server server;

    void phone({double ramGb = 8, int freeGb = 10}) =>
        AiDownloads.instance = AiDownloads(
          downloader: ModelDownloader(dir: () async => dir),
          device: () async => DeviceInfo(
            ramBytes: (ramGb * 1e9).round(),
            arm64: true,
            freeBytes: freeGb * 1000 * 1000 * 1000,
            cactusOk: true,
          ),
        );

    setUp(() {
      Get.testMode = true;
      AiSettings.useMemoryStore();
      dir = Directory.systemTemp.createTempSync('server_ai');
      server = _Server();
      ServerAi.instance = server;
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Future<bool?> Function() start(WidgetTester tester, AiTier tier) {
      bool? result;
      return () async {
        await tester.pumpWidget(
          GetMaterialApp(
            home: Builder(
              builder: (context) => TextButton(
                onPressed: () async => result = await ensureAi(context, tier),
                child: const Text('go'),
              ),
            ),
          ),
        );
        await tester.runAsync(() async {
          await tester.tap(find.text('go'));
          await Future<void>.delayed(const Duration(milliseconds: 200));
        });
        await tester.pumpAndSettle();
        return result;
      };
    }

    testWidgets('a phone that can run Nib is offered the download', (
      tester,
    ) async {
      phone();
      await start(tester, AiTier.nib)();
      expect(find.byType(AiOptInSheet), findsOneWidget);
      expect(find.byType(ServerAiSheet), findsNothing);
    });

    testWidgets('too little space is not a reason to use the server', (
      tester,
    ) async {
      phone(freeGb: 0);
      await start(tester, AiTier.nib)();
      expect(find.byType(AiOptInSheet), findsOneWidget);
    });

    testWidgets("a weak phone without a server's help hears why", (
      tester,
    ) async {
      phone(ramGb: 3.8);
      server.has = false;
      await start(tester, AiTier.nib)();
      expect(find.byType(AiOptInSheet), findsOneWidget);
      expect(find.text('Needs 6 GB of memory'), findsOneWidget);
    });

    testWidgets('a weak phone is asked, and Not now changes nothing', (
      tester,
    ) async {
      phone(ramGb: 3.8);
      await start(tester, AiTier.nib)();
      expect(find.byType(ServerAiSheet), findsOneWidget);
      expect(find.textContaining('journal.example'), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.text('Not now'));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(AiSettings.enabled, isFalse);
      expect(server.allowed(ServerAiUse.nib), isFalse);
    });

    testWidgets('agreeing to Nib leaves search off', (tester) async {
      phone(ramGb: 2.8);
      await start(tester, AiTier.nib)();
      // * ensureAi started in real time, so it goes on in real time.
      await tester.runAsync(() async {
        await tester.tap(find.text('Use my server'));
        await tester.pump();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(AiSettings.enabled, isTrue);
      expect(server.allowed(ServerAiUse.nib), isTrue);
      expect(server.allowed(ServerAiUse.search), isFalse);
      // * Not asked again.
      expect(await start(tester, AiTier.nib)(), isTrue);
      expect(find.byType(ServerAiSheet), findsNothing);
    });

    testWidgets('Settings: a switch for each thing the phone lacks', (
      tester,
    ) async {
      phone(ramGb: 3.8);
      AiSettings.enabled = true;
      await tester.pumpWidget(const GetMaterialApp(home: AiSettingsScreen()));
      await tester.runAsync(() => AiDownloads.instance.refresh());
      await tester.pumpAndSettle();
      expect(find.text('Nib on your server'), findsOneWidget);
      expect(find.text('Smart search on your server'), findsNothing);
      expect(find.textContaining('leaves it'), findsOneWidget);

      await tester.tap(find.text('Nib on your server'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use my server'));
      await tester.pumpAndSettle();
      expect(server.allowed(ServerAiUse.nib), isTrue);
      expect(find.textContaining('leaves it'), findsNothing);

      await tester.tap(find.text('Nib on your server'));
      await tester.pumpAndSettle();
      expect(server.allowed(ServerAiUse.nib), isFalse);
      expect(find.textContaining('leaves it'), findsOneWidget);
    });

    testWidgets('Settings: a consent from another phone can be undone', (
      tester,
    ) async {
      phone();
      AiSettings.enabled = true;
      server.allow(ServerAiUse.nib);
      await tester.pumpWidget(const GetMaterialApp(home: AiSettingsScreen()));
      await tester.runAsync(() => AiDownloads.instance.refresh());
      await tester.pumpAndSettle();
      expect(find.text('Smart search on your server'), findsNothing);
      await tester.tap(find.text('Nib on your server'));
      await tester.pumpAndSettle();
      expect(server.allowed(ServerAiUse.nib), isFalse);
      expect(find.text('Nib on your server'), findsNothing);
    });

    testWidgets('the Nib sheet always says it may read past entries', (
      tester,
    ) async {
      phone(ramGb: 2.8);
      AiSettings.nibReadsJournal = false;
      await start(tester, AiTier.nib)();
      expect(find.textContaining('three past entries'), findsOneWidget);
    });

    testWidgets('Settings: nothing about servers on a phone that can', (
      tester,
    ) async {
      phone();
      AiSettings.enabled = true;
      await tester.pumpWidget(const GetMaterialApp(home: AiSettingsScreen()));
      await tester.runAsync(() => AiDownloads.instance.refresh());
      await tester.pumpAndSettle();
      expect(find.textContaining('on your server'), findsNothing);
    });
  });
}

class _Server extends ServerAi {
  _Server()
    : super(
        session: () => ServerSession(
          url: Uri.parse('https://journal.example'),
          username: 'ana',
          token: 't',
          journalKey: const [1],
        ),
      );

  bool has = true;

  @override
  Future<bool> offered() async => has;
}
