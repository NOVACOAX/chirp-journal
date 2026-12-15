import 'dart:convert';

import 'package:chirp_journal/services/ai/utf8_pieces.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an emoji split across two tokens comes out whole', () {
    final out = <String>[];
    final pieces = Utf8Pieces(out.add);
    final bytes = utf8.encode('ok 😂 今天');
    // * Split inside the emoji (4 bytes) and inside 今 (3 bytes).
    pieces.add(bytes.sublist(0, 5));
    pieces.add(bytes.sublist(5, 9));
    pieces.add(bytes.sublist(9));
    pieces.close();
    expect(out.join(), 'ok 😂 今天');
    expect(out.where((s) => s.contains('�')), isEmpty);
  });
}
