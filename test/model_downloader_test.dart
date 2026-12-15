import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/services/ai/model_downloader.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

/// Serves [body], honouring Range headers unless [ignoreRange].
class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.body, {this.ignoreRange = false});
  final List<int> body;
  final bool ignoreRange;
  final ranges = <String?>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final range = options.headers['Range'] as String?;
    ranges.add(range);
    var start = 0;
    if (range != null && !ignoreRange) {
      start = int.parse(RegExp(r'bytes=(\d+)-').firstMatch(range)!.group(1)!);
    }
    final part = body.sublist(start);
    return ResponseBody(
      Stream.value(Uint8List.fromList(part)),
      start > 0 ? 206 : 200,
      headers: {
        Headers.contentLengthHeader: ['${part.length}'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

AiModel _model(List<int> body, {String? sha}) => AiModel(
  id: 'whistle',
  fileName: 'test.bin',
  url: 'https://example.test/resolve/abc/test.bin',
  sha256: sha ?? sha256.convert(body).toString(),
  bytes: body.length,
  licence: 'Apache-2.0',
  tier: AiTier.light,
);

void main() {
  late Directory dir;
  final body = utf8.encode('the quick brown fox jumps over the lazy dog' * 50);

  setUp(() => dir = Directory.systemTemp.createTempSync('models'));
  tearDown(() => dir.deleteSync(recursive: true));

  ModelDownloader downloader(
    _FakeAdapter adapter, {
    bool wifi = true,
    int free = 1 << 30,
  }) => ModelDownloader(
    dir: () async => dir,
    dio: Dio()..httpClientAdapter = adapter,
    onWifi: () async => wifi,
    freeBytes: () async => free,
  );

  test('downloads, checks the hash and is ready', () async {
    final d = downloader(_FakeAdapter(body));
    final last = await d.download(_model(body), allowMobile: false).last;
    expect(last.done, isTrue);
    expect(last.error, isNull);
    expect(await d.isReady(_model(body)), isTrue);
    expect(File('${dir.path}/test.bin').readAsBytesSync(), body);
  });

  test('resumes from the .part length', () async {
    File('${dir.path}/test.bin.part').writeAsBytesSync(body.sublist(0, 100));
    final adapter = _FakeAdapter(body);
    final d = downloader(adapter);
    await d.download(_model(body), allowMobile: true).last;
    expect(adapter.ranges, ['bytes=100-']);
    expect(File('${dir.path}/test.bin').readAsBytesSync(), body);
  });

  test('a server that ignores Range starts over', () async {
    File('${dir.path}/test.bin.part').writeAsBytesSync(body.sublist(0, 100));
    final d = downloader(_FakeAdapter(body, ignoreRange: true));
    await d.download(_model(body), allowMobile: true).last;
    expect(File('${dir.path}/test.bin').readAsBytesSync(), body);
  });

  test('hash mismatch deletes the file and reports hashMismatch', () async {
    final d = downloader(_FakeAdapter(body));
    final model = _model(body, sha: '0' * 64);
    final last = await d.download(model, allowMobile: true).last;
    expect(last.error, DownloadError.hashMismatch);
    expect(File('${dir.path}/test.bin').existsSync(), isFalse);
    expect(File('${dir.path}/test.bin.part').existsSync(), isFalse);
    expect(await d.isReady(model), isFalse);
  });

  test('isReady is false while a .part exists', () async {
    File('${dir.path}/test.bin.part').writeAsBytesSync([1, 2, 3]);
    expect(await downloader(_FakeAdapter(body)).isReady(_model(body)), isFalse);
  });

  test('cancel(deletePartial: true) removes the .part', () async {
    File('${dir.path}/test.bin.part').writeAsBytesSync([1, 2, 3]);
    final d = downloader(_FakeAdapter(body));
    await d.cancel(_model(body), deletePartial: true);
    expect(File('${dir.path}/test.bin.part').existsSync(), isFalse);
  });

  test('mobile data refused when allowMobile is false', () async {
    final d = downloader(_FakeAdapter(body), wifi: false);
    final last = await d.download(_model(body), allowMobile: false).last;
    expect(last.error, DownloadError.mobileDataOff);
  });

  test('not enough space reports noSpace', () async {
    final d = downloader(_FakeAdapter(body), free: 10);
    final last = await d.download(_model(body), allowMobile: true).last;
    expect(last.error, DownloadError.noSpace);
  });

  test('a failed write reports noSpace and ends the download', () async {
    // * A directory where the .part file should be: every write fails.
    await Directory('${dir.path}/test.bin.part').create();
    final d = downloader(_FakeAdapter(body));
    final last = await d.download(_model(body), allowMobile: true).last;
    expect(last.error, DownloadError.noSpace);
  });

  test('delete removes the model', () async {
    final d = downloader(_FakeAdapter(body));
    await d.download(_model(body), allowMobile: true).last;
    await d.delete(_model(body));
    expect(await d.isReady(_model(body)), isFalse);
  });
}
