import 'dart:convert';

import 'package:chirp_journal/services/quill_json.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('quillDocumentFromJsonString', () {
    test('parses the canonical list form', () {
      final doc = quillDocumentFromJsonString(
        jsonEncode([
          {'insert': 'Hello\n'},
        ]),
      );
      expect(doc.toPlainText(), 'Hello\n');
    });

    test('unwraps the {"ops": [...]} map form', () {
      final doc = quillDocumentFromJsonString(
        jsonEncode({
          'ops': [
            {'insert': 'Wrapped\n'},
          ],
        }),
      );
      expect(doc.toPlainText(), 'Wrapped\n');
    });

    test('handles the empty {"ops": []} written by old imports', () {
      final doc = quillDocumentFromJsonString('{"ops":[]}');
      expect(doc.toPlainText(), '\n');
    });

    test('handles null, blank, empty list and malformed input', () {
      for (final input in [null, '', '   ', '[]', '{not json', '42']) {
        expect(
          quillDocumentFromJsonString(input).toPlainText(),
          '\n',
          reason: 'input: $input',
        );
      }
    });
  });
}
