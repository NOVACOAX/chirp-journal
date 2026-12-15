import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/ai/device_check.dart';
import 'package:chirp_journal/services/ai/model_downloader.dart';
import 'package:get/get.dart';

/// One model's state on this phone.
class ModelStatus {
  const ModelStatus({
    this.received = 0,
    this.total = 0,
    this.ready = false,
    this.downloading = false,
    this.error,
  });

  final int received, total;
  final bool ready, downloading;
  final DownloadError? error;
}

/// The model downloads as the UI sees them: per-model progress, per-tier
/// readiness and whether this phone can run a tier.
class AiDownloads {
  AiDownloads({
    ModelDownloader? downloader,
    Future<DeviceInfo> Function()? device,
  }) : downloader =
           downloader ??
           ModelDownloader(
             onWifi: onUnmeteredNetwork,
             // * 0 means the phone didn't say: don't block on it.
             freeBytes: () async {
               final free = (await readDeviceInfo()).freeBytes;
               return free > 0 ? free : 1 << 62;
             },
           ),
       _device = device ?? readDeviceInfo;

  static AiDownloads? _instance;
  static AiDownloads get instance => _instance ??= AiDownloads();
  static set instance(AiDownloads d) => _instance = d;

  final ModelDownloader downloader;
  final Future<DeviceInfo> Function() _device;

  final status = {for (final m in aiModels) m.id: const ModelStatus().obs};
  final device = Rxn<DeviceInfo>();
  final _running = <AiTier, Future<DownloadError?>>{};

  bool get _cactusOk => device.value?.cactusOk ?? true;

  List<AiModel> models(AiTier tier) => tierModels(tier, cactusOk: _cactusOk);

  /// Re-reads the device and what's on disk.
  Future<void> refresh() async {
    device.value = await _device();
    for (final m in aiModels) {
      final s = status[m.id]!;
      if (s.value.downloading) continue;
      s.value = ModelStatus(
        received: await downloader.bytesOnPhone(m),
        total: m.bytes,
        ready: await downloader.isReady(m),
      );
    }
  }

  bool tierReady(AiTier tier) =>
      models(tier).every((m) => status[m.id]!.value.ready);

  bool tierDownloading(AiTier tier) =>
      models(tier).any((m) => status[m.id]!.value.downloading);

  /// 0–1 over the tier's models.
  double tierProgress(AiTier tier) {
    final list = models(tier);
    final total = list.fold<int>(0, (a, m) => a + m.bytes);
    final got = list.fold<int>(0, (a, m) {
      final s = status[m.id]!.value;
      return a + (s.ready ? m.bytes : s.received);
    });
    return total == 0 ? 0 : got / total;
  }

  TierSupport support(AiTier tier) {
    final d = device.value ?? DeviceInfo.unknown;
    final have = models(
      tier,
    ).fold<int>(0, (a, m) => a + status[m.id]!.value.received);
    return tierSupport(
      tier,
      ramBytes: d.ramBytes,
      arm64: d.arm64,
      freeBytes: d.freeBytes,
      downloadedBytes: have,
      cactusOk: d.cactusOk,
    );
  }

  /// Downloads [tier]'s models one after another. Null when all are ready.
  Future<DownloadError?> downloadTier(AiTier tier) =>
      _running[tier] ??= _download(tier).whenComplete(() {
        // * A block, not `=> remove`: whenComplete waits on a returned
        // * future, and the removed one is this run itself.
        _running.remove(tier);
      });

  Future<DownloadError?> _download(AiTier tier) async {
    for (final m in models(tier)) {
      final s = status[m.id]!;
      if (s.value.ready) continue;
      DownloadProgress? last;
      try {
        await for (final p in downloader.download(
          m,
          allowMobile: AiSettings.mobileData,
        )) {
          last = p;
          s.value = ModelStatus(
            received: p.received,
            total: p.total,
            downloading: !p.done && p.error == null,
            ready: p.done,
            error: p.error,
          );
        }
      } catch (e) {
        debugPrint('Model download failed: $e');
      }
      if (last == null || !last.done) {
        s.value = ModelStatus(
          received: await downloader.bytesOnPhone(m),
          total: m.bytes,
          error: last?.error,
        );
        return last?.error ?? DownloadError.network;
      }
    }
    return null;
  }

  Future<void> cancelAll({bool deletePartial = false}) async {
    for (final m in aiModels) {
      await downloader.cancel(m, deletePartial: deletePartial);
      final s = status[m.id]!;
      s.value = ModelStatus(
        received: deletePartial && !s.value.ready ? 0 : s.value.received,
        total: m.bytes,
        ready: s.value.ready,
      );
    }
  }

  /// Deletes [tier]'s own models: the chat model for Nib; everything for
  /// Light (Nib can't run without it).
  Future<void> deleteTier(AiTier tier) async {
    for (final m in aiModels) {
      if (tier == AiTier.nib && m.tier != AiTier.nib) continue;
      await downloader.delete(m);
      status[m.id]!.value = ModelStatus(total: m.bytes);
    }
  }
}
