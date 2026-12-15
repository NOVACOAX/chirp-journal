import 'dart:io';

import 'package:chirp_journal/services/ai/ai_downloads.dart';
import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/device_check.dart';
import 'package:chirp_journal/services/ai/model_downloader.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('downloadTier finishes and reports why it stopped', () async {
    AiSettings.useMemoryStore();
    final dir = await Directory.systemTemp.createTemp('models');
    addTearDown(() => dir.delete(recursive: true));
    final downloads = AiDownloads(
      downloader: ModelDownloader(
        dir: () async => dir,
        onWifi: () async => false,
      ),
      device: () async => DeviceInfo.unknown,
    );
    final error = await downloads
        .downloadTier(AiTier.light)
        .timeout(const Duration(seconds: 5));
    expect(error, DownloadError.mobileDataOff);
    // * A second try starts afresh rather than returning the old run.
    expect(
      await downloads
          .downloadTier(AiTier.light)
          .timeout(const Duration(seconds: 5)),
      DownloadError.mobileDataOff,
    );
  });
}
