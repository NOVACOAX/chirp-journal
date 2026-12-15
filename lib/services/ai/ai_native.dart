import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:chirp_journal/services/ai/utf8_pieces.dart';
import 'package:ffi/ffi.dart';

typedef _TokenCbC = Void Function(Pointer<Utf8> piece, Pointer<Void> user);

/// Thrown when a native AI call fails; [message] is chirp_last_error().
class AiNativeError implements Exception {
  AiNativeError(this.call, this.message);
  final String call;
  final String message;
  @override
  String toString() => 'AiNativeError($call): $message';
}

/// dart:ffi bindings to `libchirp_ai` (native/chirp_ai.h). Blocking calls:
/// run them on the AI worker isolate, never on the UI isolate.
class AiNative {
  AiNative([DynamicLibrary? lib]) : _lib = lib ?? _open();

  final DynamicLibrary _lib;

  static DynamicLibrary _open() {
    if (Platform.isAndroid) return DynamicLibrary.open('libchirp_ai.so');
    // iOS: ChirpAI.framework, linked into Runner by ios/ChirpAI.podspec.
    try {
      return DynamicLibrary.open('ChirpAI.framework/ChirpAI');
    } on ArgumentError {
      return DynamicLibrary.process();
    }
  }

  late final _llmLoad = _lib
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Int32, Int32),
        int Function(Pointer<Utf8>, int, int)
      >('chirp_llm_load');
  late final _llmChat = _lib
      .lookupFunction<
        Int32 Function(
          Int32,
          Pointer<Utf8>,
          Int32,
          Pointer<NativeFunction<_TokenCbC>>,
          Pointer<Void>,
        ),
        int Function(
          int,
          Pointer<Utf8>,
          int,
          Pointer<NativeFunction<_TokenCbC>>,
          Pointer<Void>,
        )
      >('chirp_llm_chat');
  late final _llmStop = _lib
      .lookupFunction<Void Function(Int32), void Function(int)>(
        'chirp_llm_stop',
      );
  late final _llmFree = _lib
      .lookupFunction<Void Function(Int32), void Function(int)>(
        'chirp_llm_free',
      );
  late final _embedLoad = _lib
      .lookupFunction<
        Int32 Function(Pointer<Utf8>),
        int Function(Pointer<Utf8>)
      >('chirp_embed_load');
  late final _embed = _lib
      .lookupFunction<
        Int32 Function(Int32, Pointer<Utf8>, Pointer<Float>, Int32),
        int Function(int, Pointer<Utf8>, Pointer<Float>, int)
      >('chirp_embed');
  late final _embedFree = _lib
      .lookupFunction<Void Function(Int32), void Function(int)>(
        'chirp_embed_free',
      );
  late final _cactusLoad = _lib
      .lookupFunction<
        Int32 Function(Pointer<Utf8>),
        int Function(Pointer<Utf8>)
      >('chirp_cactus_load');
  late final _transcribe = _lib
      .lookupFunction<
        Int32 Function(
          Pointer<Float>,
          Int32,
          Pointer<Utf8>,
          Pointer<Utf8>,
          Int32,
        ),
        int Function(Pointer<Float>, int, Pointer<Utf8>, Pointer<Utf8>, int)
      >('chirp_transcribe');
  late final _streamTranscribe = _lib
      .lookupFunction<
        Int32 Function(
          Pointer<Float>,
          Int32,
          Pointer<Utf8>,
          Pointer<Utf8>,
          Int32,
        ),
        int Function(Pointer<Float>, int, Pointer<Utf8>, Pointer<Utf8>, int)
      >('chirp_stream_transcribe');
  late final _streamStop = _lib
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Int32),
        int Function(Pointer<Utf8>, int)
      >('chirp_stream_stop');
  late final _describe = _lib
      .lookupFunction<
        Int32 Function(Pointer<Uint8>, Int32, Int32, Pointer<Utf8>, Int32),
        int Function(Pointer<Uint8>, int, int, Pointer<Utf8>, int)
      >('chirp_describe');
  late final _lastError = _lib
      .lookupFunction<Pointer<Utf8> Function(), Pointer<Utf8> Function()>(
        'chirp_last_error',
      );

  static const _outCap = 64 * 1024;

  String lastError() {
    final p = _lastError();
    return p == nullptr ? '' : p.toDartString();
  }

  int _check(String call, int result) {
    if (result < 0) throw AiNativeError(call, lastError());
    return result;
  }

  int llmLoad(String path, {int nCtx = 4096, int nThreads = 4}) => using(
    (a) => _check(
      'llm_load',
      _llmLoad(path.toNativeUtf8(allocator: a), nCtx, nThreads),
    ),
  );

  /// Generates a reply to [messages] (`{role, content}` maps), calling
  /// [onToken] with each piece. Returns the number of tokens.
  int llmChat(
    int handle,
    List<Map<String, String>> messages,
    int maxTokens,
    void Function(String piece) onToken,
  ) {
    // * A piece can end mid-character: decode the bytes as one stream.
    final pieces = Utf8Pieces(onToken);
    final callback = NativeCallable<_TokenCbC>.isolateLocal((
      Pointer<Utf8> piece,
      Pointer<Void> _,
    ) {
      pieces.add(
        Uint8List.fromList(piece.cast<Uint8>().asTypedList(piece.length)),
      );
    });
    try {
      return using(
        (a) => _check(
          'llm_chat',
          _llmChat(
            handle,
            jsonEncode(messages).toNativeUtf8(allocator: a),
            maxTokens,
            callback.nativeFunction,
            nullptr,
          ),
        ),
      );
    } finally {
      callback.close();
      pieces.close();
    }
  }

  void llmStop(int handle) => _llmStop(handle);
  void llmFree(int handle) => _llmFree(handle);

  int embedLoad(String path) => using(
    (a) => _check('embed_load', _embedLoad(path.toNativeUtf8(allocator: a))),
  );

  Float32List embed(int handle, String text, {int cap = 2048}) => using((a) {
    final out = a<Float>(cap);
    final n = _check(
      'embed',
      _embed(handle, text.toNativeUtf8(allocator: a), out, cap),
    );
    return Float32List.fromList(out.asTypedList(n));
  });

  void embedFree(int handle) => _embedFree(handle);

  void cactusLoad(String path) => using(
    (a) => _check('cactus_load', _cactusLoad(path.toNativeUtf8(allocator: a))),
  );

  String _withPcm(
    String call,
    Float32List pcm,
    String lang,
    int Function(Pointer<Float>, int, Pointer<Utf8>, Pointer<Utf8>, int) fn,
  ) => using((a) {
    final buf = a<Float>(pcm.isEmpty ? 1 : pcm.length);
    buf.asTypedList(pcm.length).setAll(0, pcm);
    final out = a<Uint8>(_outCap).cast<Utf8>();
    _check(
      call,
      fn(buf, pcm.length, lang.toNativeUtf8(allocator: a), out, _outCap),
    );
    return out.toDartString();
  });

  String transcribe(Float32List pcm, String lang) =>
      _withPcm('transcribe', pcm, lang, _transcribe);

  String streamTranscribe(Float32List pcm, String lang) =>
      _withPcm('stream_transcribe', pcm, lang, _streamTranscribe);

  String streamStop() => using((a) {
    final out = a<Uint8>(_outCap).cast<Utf8>();
    _check('stream_stop', _streamStop(out, _outCap));
    return out.toDartString();
  });

  /// Mirage's description of an RGB image (3 bytes per pixel), as the
  /// engine's JSON text.
  String describe(Uint8List rgb, int width, int height) => using((a) {
    final buf = a<Uint8>(rgb.length);
    buf.asTypedList(rgb.length).setAll(0, rgb);
    final out = a<Uint8>(_outCap).cast<Utf8>();
    _check('describe', _describe(buf, width, height, out, _outCap));
    return out.toDartString();
  });
}
