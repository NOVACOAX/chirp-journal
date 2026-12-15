import 'dart:io';

import 'package:chirp_journal/screens/settings/ai_settings.dart';
import 'package:chirp_journal/services/ai/ai_downloads.dart';
import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/device_check.dart';
import 'package:chirp_journal/services/ai/model_downloader.dart';
import 'package:chirp_journal/widgets/ai/ai_opt_in_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'support/fake_ai_backend.dart';

class _RecordingDownloader extends ModelDownloader {
  _RecordingDownloader(Directory dir) : super(dir: () async => dir);
  final cancelled = <String>[];
  @override
  Future<void> cancel(AiModel m, {bool deletePartial = false}) async {
    cancelled.add('${m.id}:$deletePartial');
    await super.cancel(m, deletePartial: deletePartial);
  }
}

DeviceInfo _device({double ramGb = 8}) => DeviceInfo(
  ramBytes: (ramGb * 1e9).round(),
  arm64: true,
  freeBytes: 10 * 1000 * 1000 * 1000,
  cactusOk: true,
);

void main() {
  late Directory dir;
  late _RecordingDownloader downloader;
  late FakeAiBackend backend;

  setUp(() {
    Get.testMode = true;
    AiSettings.useMemoryStore();
    dir = Directory.systemTemp.createTempSync('ai');
    downloader = _RecordingDownloader(dir);
    backend = FakeAiBackend();
    AiService.instance = AiService(
      backend: backend,
      enabled: () => AiSettings.enabled,
      modelPath: (id) async => '/m/$id',
    );
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test(
    'switching AI off cancels downloads, deletes partials and unloads',
    () async {
      AiDownloads.instance = AiDownloads(
        downloader: downloader,
        device: () async => _device(),
      );
      AiSettings.enabled = true;
      File(
        '${dir.path}/${aiModel('chat').fileName}.part',
      ).writeAsBytesSync([1]);
      await AiService.instance.chat(const [ChatMessage('user', 'hi')]).toList();
      expect(backend.loaded, contains('chat'));

      await setAiEnabled(false);

      expect(AiSettings.enabled, isFalse);
      expect(downloader.cancelled, contains('chat:true'));
      expect(
        File('${dir.path}/${aiModel('chat').fileName}.part').existsSync(),
        isFalse,
      );
      expect(backend.loaded, isEmpty);
    },
  );

  testWidgets("a tier the phone can't run shows its reason", (tester) async {
    AiDownloads.instance = AiDownloads(
      downloader: downloader,
      device: () async => _device(ramGb: 3.8),
    );
    AiSettings.enabled = true;
    await tester.pumpWidget(const GetMaterialApp(home: AiSettingsScreen()));
    await tester.runAsync(() => AiDownloads.instance.refresh());
    await tester.pumpAndSettle();
    expect(find.text('Needs 6 GB of memory'), findsOneWidget);
    expect(find.text('Needs 4 GB of memory'), findsNothing);
  });

  testWidgets('with AI off, files left on the phone can be deleted', (
    tester,
  ) async {
    final d = AiDownloads.instance = AiDownloads(
      downloader: downloader,
      device: () async => _device(ramGb: 8),
    );
    AiSettings.enabled = false;
    await tester.pumpWidget(const GetMaterialApp(home: AiSettingsScreen()));
    await tester.runAsync(() => d.refresh());
    await tester.pumpAndSettle();
    expect(find.text('Downloaded AI files'), findsNothing);

    d.status['chat']!.value = ModelStatus(
      received: aiModel('chat').bytes,
      total: aiModel('chat').bytes,
      ready: true,
    );
    await tester.pumpAndSettle();
    expect(find.text('Still on this phone · 1.0 GB'), findsOneWidget);
    await tester.runAsync(() async {
      await tester.tap(find.text('Delete'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.text('Downloaded AI files'), findsNothing);
  });

  testWidgets('ensureAi returns false on Not now', (tester) async {
    AiDownloads.instance = AiDownloads(
      downloader: downloader,
      device: () async => _device(),
    );
    bool? result;
    await tester.pumpWidget(
      GetMaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await ensureAi(context, AiTier.nib),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    // ensureAi reads the models folder first (real file I/O).
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('Nib runs on your phone'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
    expect(AiSettings.enabled, isFalse);
  });
}
