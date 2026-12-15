// Smoke test for libchirp_ai on a device or emulator (not CI). Run
// `flutter test integration_test/ai_native_test.dart -d emulator-5554`, and
// once the app is installed, push the models and fixtures, then a `done`
// file, to the app's external files dir:
//
//   D=/sdcard/Android/data/com.magpiethebrand.journal.debug/files/models
//   adb shell mkdir -p $D
//   adb push Qwen3-1.7B-IQ4_XS.gguf multilingual-e5-small-q8_0.gguf \
//     whistle.cact mirage.cact integration_test/fixtures/* $D/
//   adb shell touch $D/done
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:chirp_journal/services/ai/ai_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

double _cosine(Float32List a, Float32List b) {
  var dot = 0.0;
  for (var i = 0; i < a.length; i++) {
    dot += a[i] * b[i];
  }
  return dot; // vectors come back normalized
}

/// Float samples of a 32-bit float WAV file.
Float32List _wavFloats(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  var at = 12;
  while (at + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(at, at + 4));
    final size = data.getUint32(at + 4, Endian.little);
    if (id == 'data') {
      return Float32List.fromList(
        bytes.buffer.asFloat32List(bytes.offsetInBytes + at + 8, size ~/ 4),
      );
    }
    at += 8 + size;
  }
  throw StateError('no data chunk');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late String dir;
  final ai = AiNative();
  final log = StringBuffer();

  setUpAll(() async {
    dir = '${(await getExternalStorageDirectory())!.path}/models';
    // flutter test reinstalls the app, which wipes this folder: the files
    // are pushed while the test waits (see the header).
    for (var i = 0; i < 300; i++) {
      if (File('$dir/done').existsSync()) return;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    fail('models were not pushed to $dir');
  });

  tearDownAll(() {
    // ignore: avoid_print
    print('SPIKE RESULTS\n$log');
  });

  testWidgets('chat streams a reply', (tester) async {
    final load = Stopwatch()..start();
    ai.llmLoad('$dir/Qwen3-1.7B-IQ4_XS.gguf');
    log.writeln('chat load ms: ${load.elapsedMilliseconds}');

    final pieces = <String>[];
    final clock = Stopwatch()..start();
    int? firstMs;
    final n = ai.llmChat(
      0,
      [
        {'role': 'system', 'content': 'Reply in one short sentence.'},
        {'role': 'user', 'content': 'Say hi /no_think'},
      ],
      64,
      (piece) {
        firstMs ??= clock.elapsedMilliseconds;
        pieces.add(piece);
      },
    );
    final ms = clock.elapsedMilliseconds;
    log.writeln('chat reply: ${pieces.join()}');
    log.writeln(
      'chat tokens: $n, first token ms: $firstMs, '
      'tok/s overall: ${(n * 1000 / max(ms, 1)).toStringAsFixed(1)}',
    );
    expect(n, greaterThan(0));
    expect(pieces, isNotEmpty);
  });

  testWidgets("Nib's voice on 10 test messages", (tester) async {
    const system = """
You are Nib, a small magpie who lives in the writer's journal app and collects shiny moments. You are a good listener: warm, curious, plain words.
- Reply in 1 to 3 short sentences.
- Ask at most one gentle question.
- Reflect back what the writer feels. Don't give advice unless they ask.
- Never diagnose. You are not a therapist and not a human.
- If the writer may be in danger, be kind and encourage them to reach out to someone they trust or a helpline.
- Start every reply with one tag: [curious] [happy] [sad] [love] [proud] [surprised] [shy].
- Reply in the writer's language.""";
    const messages = [
      'long day. work was a lot',
      'I finally finished my thesis!!',
      "my grandma passed away last week and I can't stop thinking about her",
      'nothing much happened today',
      'I had a fight with Sam again',
      'went to the beach with friends, it was amazing',
      "I can't sleep, my mind keeps racing",
      'should I quit my job?',
      'hoy me siento un poco sola',
      "honestly I don't see the point of anything anymore",
    ];
    var tokens = 0, ms = 0;
    for (final m in messages) {
      final out = StringBuffer();
      final clock = Stopwatch()..start();
      tokens += ai.llmChat(
        0,
        [
          {'role': 'system', 'content': system},
          {'role': 'user', 'content': '$m /no_think'},
        ],
        120,
        out.write,
      );
      ms += clock.elapsedMilliseconds;
      final reply = out
          .toString()
          .replaceAll(RegExp(r'<think>[\s\S]*?</think>'), '')
          .trim();
      log.writeln('> $m\n< $reply');
    }
    log.writeln(
      'voice tok/s: ${(tokens * 1000 / max(ms, 1)).toStringAsFixed(1)}',
    );
  });

  testWidgets('embeddings rank meaning', (tester) async {
    ai.embedLoad('$dir/multilingual-e5-small-q8_0.gguf');
    final clock = Stopwatch()..start();
    final beach = ai.embed(0, 'query: day at the beach');
    final ms = clock.elapsedMilliseconds;
    final sea = ai.embed(0, 'passage: swam in the sea, sand everywhere');
    final tax = ai.embed(0, 'passage: filled in my tax return');
    log.writeln(
      'embed dims: ${beach.length}, ms: $ms, '
      'beach/sea ${_cosine(beach, sea).toStringAsFixed(3)}, '
      'beach/tax ${_cosine(beach, tax).toStringAsFixed(3)}',
    );
    expect(beach.length, greaterThan(0));
    expect(_cosine(beach, sea), greaterThan(_cosine(beach, tax)));
  });

  testWidgets('a text longer than the embedding model reads is cut', (
    tester,
  ) async {
    ai.embedLoad('$dir/multilingual-e5-small-q8_0.gguf');
    expect(ai.embed(0, 'passage: ${'海' * 900}'), isNotEmpty);
  });

  testWidgets('Whistle transcribes', (tester) async {
    ai.cactusLoad('$dir/whistle.cact');
    final pcm = _wavFloats(await File('$dir/hello.wav').readAsBytes());
    final clock = Stopwatch()..start();
    final text = ai.transcribe(pcm, 'en');
    log.writeln('whistle ms: ${clock.elapsedMilliseconds}, text: $text');
    expect(text.toLowerCase(), contains('beach'));
  });

  testWidgets('Mirage describes', (tester) async {
    ai.cactusLoad('$dir/mirage.cact');
    final image = img.decodeJpg(await File('$dir/leaves.jpg').readAsBytes())!;
    final rgb = image.getBytes(order: img.ChannelOrder.rgb);
    final clock = Stopwatch()..start();
    final text = ai.describe(rgb, image.width, image.height);
    log.writeln('mirage ms: ${clock.elapsedMilliseconds}, out: $text');
    expect(
      text.toLowerCase(),
      anyOf(
        contains('leaf'),
        contains('leaves'),
        contains('plant'),
        contains('green'),
        contains('foliage'),
      ),
    );
  });
}
