import 'dart:async';
import 'dart:io';

import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

enum DownloadError { hashMismatch, noSpace, network, mobileDataOff }

class DownloadProgress {
  const DownloadProgress(this.received, this.total, {this.error});
  final int received;
  final int total;
  final DownloadError? error;

  /// Finished and checked.
  bool get done => error == null && received >= total;
}

/// Downloads the AI models into `<app support>/models/`, resuming from a
/// `.part` file and checking each file's SHA-256 before it counts.
/// The files are never synced or exported.
class ModelDownloader {
  ModelDownloader({
    Future<Directory> Function()? dir,
    Dio? dio,
    Future<bool> Function()? onWifi,
    Future<int> Function()? freeBytes,
  }) : _dir = dir ?? defaultModelsDir,
       _dio = dio ?? Dio(),
       _onWifi = onWifi ?? (() async => true),
       _freeBytes = freeBytes ?? (() async => 1 << 62);

  final Future<Directory> Function() _dir;
  final Dio _dio;
  final Future<bool> Function() _onWifi;
  final Future<int> Function() _freeBytes;
  final _cancels = <String, CancelToken>{};

  static Future<Directory> defaultModelsDir() async {
    final dir = Directory(
      '${(await getApplicationSupportDirectory()).path}/models',
    );
    await dir.create(recursive: true);
    return dir;
  }

  Future<File> file(AiModel m) async =>
      File('${(await _dir()).path}/${m.fileName}');
  Future<File> _part(AiModel m) async =>
      File('${(await _dir()).path}/${m.fileName}.part');

  /// Bytes of [m] on the phone, finished or partial.
  Future<int> bytesOnPhone(AiModel m) async {
    final f = await file(m);
    if (await f.exists()) return f.length();
    final p = await _part(m);
    return await p.exists() ? p.length() : 0;
  }

  Future<bool> isReady(AiModel m) async =>
      await (await file(m)).exists() && !await (await _part(m)).exists();

  Stream<DownloadProgress> download(
    AiModel m, {
    required bool allowMobile,
  }) async* {
    if (await isReady(m)) {
      yield DownloadProgress(m.bytes, m.bytes);
      return;
    }
    if (!allowMobile && !await _onWifi()) {
      yield DownloadProgress(0, m.bytes, error: DownloadError.mobileDataOff);
      return;
    }
    final part = await _part(m);
    var have = await part.exists() ? await part.length() : 0;
    if (have > m.bytes) {
      await part.delete();
      have = 0;
    }
    if (await _freeBytes() < m.bytes - have) {
      yield DownloadProgress(have, m.bytes, error: DownloadError.noSpace);
      return;
    }

    final cancel = _cancels[m.id] = CancelToken();
    // * Awaited writes, so a full disk shows up at the chunk that hit it
    // * (an IOSink only reports it at close, after the whole download).
    RandomAccessFile? out;
    Future<void> closeQuietly() async {
      final f = out;
      out = null;
      try {
        await f?.close();
      } on FileSystemException {
        // Already failing; the error below says why.
      }
    }

    try {
      final response = await _dio.get<ResponseBody>(
        m.url,
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          headers: {if (have > 0) 'Range': 'bytes=$have-'},
        ),
      );
      // A 200 to a Range request means the server sent the whole file.
      if (have > 0 && response.statusCode != 206) have = 0;
      final file = out = await part.open(
        mode: have > 0 ? FileMode.append : FileMode.write,
      );
      var received = have;
      var lastReport = 0;
      await for (final chunk in response.data!.stream) {
        await file.writeFrom(chunk);
        received += chunk.length;
        if (received - lastReport >= 1 << 20) {
          lastReport = received;
          yield DownloadProgress(received, m.bytes);
        }
      }
      out = null;
      await file.close();
    } on DioException catch (e) {
      await closeQuietly();
      if (CancelToken.isCancel(e)) return;
      yield DownloadProgress(
        await bytesOnPhone(m),
        m.bytes,
        error: DownloadError.network,
      );
      return;
    } on FileSystemException {
      cancel.cancel();
      await closeQuietly();
      yield DownloadProgress(have, m.bytes, error: DownloadError.noSpace);
      return;
    } finally {
      _cancels.remove(m.id);
    }

    final digest = await sha256.bind(part.openRead()).first;
    if (digest.toString() != m.sha256) {
      await part.delete();
      yield DownloadProgress(0, m.bytes, error: DownloadError.hashMismatch);
      return;
    }
    await part.rename((await file(m)).path);
    yield DownloadProgress(m.bytes, m.bytes);
  }

  /// Stops a running download. Keeps the `.part` for resuming unless
  /// [deletePartial].
  Future<void> cancel(AiModel m, {bool deletePartial = false}) async {
    _cancels.remove(m.id)?.cancel();
    if (deletePartial) {
      final part = await _part(m);
      if (await part.exists()) await part.delete();
    }
  }

  Future<void> delete(AiModel m) async {
    await cancel(m, deletePartial: true);
    final f = await file(m);
    if (await f.exists()) await f.delete();
  }
}
