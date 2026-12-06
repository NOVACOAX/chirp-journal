import 'dart:convert';

import 'package:flutter_quill/flutter_quill.dart';

/// The smallest valid Quill delta: Quill rejects an empty op list and
/// requires the document to end with a newline.
const List<Map<String, dynamic>> emptyQuillOps = [
  {'insert': '\n'},
];

/// Normalises a stored `JournalModel.json` string into a list of Quill ops.
///
/// Accepts the canonical list form (`[{"insert": ...}]`), the wrapped map form
/// (`{"ops": [...]}`) that older imports wrote for empty entries, and falls
/// back to an empty document for blank, malformed, or empty input.
List<dynamic> quillOpsFromJsonString(String? jsonString) {
  if (jsonString == null || jsonString.trim().isEmpty) {
    return List.of(emptyQuillOps);
  }
  dynamic decoded;
  try {
    decoded = jsonDecode(jsonString);
  } on FormatException {
    return List.of(emptyQuillOps);
  }
  if (decoded is Map && decoded['ops'] is List) {
    decoded = decoded['ops'];
  }
  if (decoded is List && decoded.isNotEmpty) {
    return decoded;
  }
  return List.of(emptyQuillOps);
}

/// Builds a Quill [Document] from a stored `JournalModel.json` string without
/// throwing, so one bad entry can't break the list or editor.
Document quillDocumentFromJsonString(String? jsonString) {
  try {
    return Document.fromJson(quillOpsFromJsonString(jsonString));
  } catch (_) {
    return Document();
  }
}
