import 'dart:convert';

/// Joins the model's token pieces into text. A token can end in the middle
/// of a character (emoji, Chinese, Japanese, Korean), so the bytes are
/// decoded as one stream and only whole characters are passed on.
class Utf8Pieces {
  Utf8Pieces(void Function(String text) onText)
    : _bytes = utf8.decoder.startChunkedConversion(_Out(onText));

  final ByteConversionSink _bytes;

  void add(List<int> bytes) => _bytes.add(bytes);

  /// Ends the stream; a character cut off at the very end is dropped.
  void close() {
    try {
      _bytes.close();
    } on FormatException {
      // An unfinished character at the end: nothing to show for it.
    }
  }
}

class _Out implements Sink<String> {
  _Out(this._onText);
  final void Function(String) _onText;

  @override
  void add(String data) {
    if (data.isNotEmpty) _onText(data);
  }

  @override
  void close() {}
}
