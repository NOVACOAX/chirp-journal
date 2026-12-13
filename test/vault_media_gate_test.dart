import 'dart:async';
import 'dart:io';

import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/journal/media_carousel.dart';
import 'package:chirp_journal/screens/media/media_media_indicator.dart';
import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/vault/vault_media.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/vault/vault_lock_icon.dart';
import 'package:chirp_journal/widgets/local_thumbnail.dart';
import 'package:chirp_journal/widgets/vault/vault_media_gate.dart';
import 'package:chirp_journal/widgets/video_thumbnail_widget.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

/// Writes the plain file only when [release] completes.
class _SlowCipher implements JournalCipher {
  final release = Completer<void>();
  int decrypted = 0;

  @override
  Future<void> decryptFile(File source, File target) async {
    await release.future;
    decrypted++;
    await target.writeAsBytes([1, 2, 3]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late String videoPath;

  setUp(() {
    root = Directory.systemTemp.createTempSync('vault_media_gate_test');
    appData.value = AppData()..directory = root.path;
    FlutterSecureStorage.setMockInitialValues({});
    DecryptedMedia.useAccount('uid-1');
    DecryptedMedia.resetChain();
    final videos = Directory('${root.path}/media/videos')
      ..createSync(recursive: true);
    File('${videos.path}/v_enc.cjm').writeAsBytesSync([9]);
    videoPath = '${videos.path}/clip.mp4';
  });

  tearDown(() {
    VaultMediaQueue.cancel();
    root.deleteSync(recursive: true);
  });

  Widget gate(String path) => MaterialApp(
    home: Scaffold(
      body: VaultMediaGate(
        path: path,
        builder: (context) => const Text('the video'),
      ),
    ),
  );

  testWidgets('a pending vault video shows a ring, then the video', (
    tester,
  ) async {
    final cipher = _SlowCipher();
    VaultMediaQueue.start(cipher, [
      (plain: 'clip.mp4', enc: 'v_enc.cjm', kind: Filetype.video),
    ]);
    await tester.pumpWidget(gate(videoPath));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('the video'), findsNothing);

    cipher.release.complete();
    // * Real file work, then the fake-time work waiting on it.
    for (var i = 0; i < 20 && cipher.decrypted == 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(cipher.decrypted, 1);
    expect(File(videoPath).existsSync(), isTrue);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('the video'), findsOneWidget);
  });

  testWidgets('media outside the vault shows straight away', (tester) async {
    await tester.pumpWidget(gate('${root.path}/media/images/plain.jpg'));
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('the video'), findsOneWidget);
  });

  /// Real file work, then the fake-time work waiting on it.
  Future<void> letFilesFinish(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
  }

  testWidgets('a photo thumbnail waits for a vault photo to be decrypted', (
    tester,
  ) async {
    final images = Directory('${root.path}/media/images')
      ..createSync(recursive: true);
    File('${images.path}/v_photo.cjm').writeAsBytesSync([9]);
    final cipher = _SlowCipher();
    VaultMediaQueue.start(cipher, [
      (plain: 'photo.jpg', enc: 'v_photo.cjm', kind: Filetype.image),
    ]);
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: LocalThumbnail(imagePath: '${images.path}/photo.jpg'),
        ),
      ),
    );
    await letFilesFinish(tester);
    // * Not given up on as a missing photo while it is being decrypted.
    expect(find.byIcon(Icons.photo), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    cipher.release.complete();
    await letFilesFinish(tester);
    expect(cipher.decrypted, 1);
  });

  testWidgets('a vault video tile shows a plain mark without decrypting the '
      'video', (tester) async {
    final cipher = _SlowCipher()..release.complete();
    VaultMediaQueue.start(cipher, [
      (plain: 'clip.mp4', enc: 'v_enc.cjm', kind: Filetype.video),
    ]);
    await tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: ThumbnailWidget(
            videoPath: videoPath,
            height: 200,
            aspectRatio: 1,
          ),
        ),
      ),
    );
    await letFilesFinish(tester);
    expect(find.byIcon(Icons.error), findsNothing);
    expect(find.byIcon(Icons.videocam_outlined), findsOneWidget);
    expect(cipher.decrypted, 0);
    expect(VaultMediaQueue.isPending('clip.mp4'), isTrue);
  });

  testWidgets('the editor\'s media strip waits for a vault photo', (
    tester,
  ) async {
    final images = Directory('${root.path}/media/images')
      ..createSync(recursive: true);
    File('${images.path}/v_photo.cjm').writeAsBytesSync([9]);
    VaultMediaQueue.start(_SlowCipher(), [
      (plain: 'photo.jpg', enc: 'v_photo.cjm', kind: Filetype.image),
    ]);
    allJournalEntries.add(
      JournalModel(
        id: 'v1',
        timestamp: DateTime(2026, 12, 6),
        images: ['photo.jpg'],
        privacyLevel: 2,
      ),
    );
    addTearDown(allJournalEntries.clear);
    await tester.pumpWidget(
      const GetMaterialApp(
        home: Scaffold(
          body: JournalCarousel(journalId: 'v1', title: 'Entry'),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('a vault entry\'s Media tile shows a lock', (tester) async {
    Future<void> tile(int level) => tester.pumpWidget(
      GetMaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 300,
            height: 300,
            child: MediaIndicator(
              entry: JournalModel(
                id: 'e',
                timestamp: DateTime(2026, 12, 6),
                privacyLevel: level,
              ),
              constraints: const BoxConstraints(maxWidth: 300),
              media: 'gone.jpg',
              mediaType: 'image',
            ),
          ),
        ),
      ),
    );
    await tile(2);
    expect(find.byType(VaultLockIcon), findsOneWidget);
    await tile(0);
    expect(find.byType(VaultLockIcon), findsNothing);
  });
}
