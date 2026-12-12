import 'dart:convert';

import 'package:chirp_journal/services/app_actions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A file another app shared, already copied into the cache.
class SharedFile {
  const SharedFile(this.path, this.mime);

  final String path;
  final String mime;
}

/// What another app shared to Chirp in one go.
class SharedPayload {
  const SharedPayload({
    this.text,
    this.subject,
    this.files = const [],
    this.failed = 0,
  });

  /// From the `chirp/share` channel's map.
  factory SharedPayload.fromMap(Map<Object?, Object?> map) => SharedPayload(
    text: map['text'] as String?,
    subject: map['subject'] as String?,
    files: [
      for (final f in (map['files'] as List?) ?? const [])
        if (f is Map && f['path'] is String)
          SharedFile(f['path'] as String, (f['mime'] as String?) ?? ''),
    ],
    failed: (map['failed'] as int?) ?? 0,
  );

  final String? text;
  final String? subject;
  final List<SharedFile> files;

  /// Items the phone couldn't read.
  final int failed;

  bool get isEmpty =>
      (text?.trim().isEmpty ?? true) &&
      (subject?.trim().isEmpty ?? true) &&
      files.isEmpty &&
      failed == 0;
}

/// The entry's text: the [subject] (a page title, say) on its own first
/// line, unless the [text] already starts with it. Null when both are empty.
String? sharedBodyText(String? text, String? subject) {
  final t = text?.trim() ?? '';
  final s = subject?.trim() ?? '';
  if (s.isEmpty) return t.isEmpty ? null : t;
  if (t.isEmpty) return s;
  if (t.startsWith(s)) return t;
  return '$s\n$t';
}

final _url = RegExp(r'https?://[^\s<>"]+');

/// [body] as Quill delta JSON, with web addresses as links.
String sharedDeltaJson(String body) {
  final ops = <Map<String, Object>>[];
  var at = 0;
  for (final m in _url.allMatches(body)) {
    var url = m.group(0)!;
    // * A full stop or bracket after an address belongs to the sentence.
    while (url.isNotEmpty && '.,;:!?)]}\''.contains(url[url.length - 1])) {
      url = url.substring(0, url.length - 1);
    }
    if (m.start > at) ops.add({'insert': body.substring(at, m.start)});
    ops.add({
      'insert': url,
      'attributes': {'link': url},
    });
    at = m.start + url.length;
  }
  final rest = at < body.length ? body.substring(at) : '';
  ops.add({'insert': '$rest\n'});
  return jsonEncode(ops);
}

/// Which picker kind a shared file's [mime] type is, or null when Chirp
/// doesn't take it.
FileSelectType? selectTypeForMime(String mime) {
  final m = mime.toLowerCase();
  if (m.startsWith('image/')) return FileSelectType.image;
  if (m.startsWith('video/')) return FileSelectType.video;
  if (m.startsWith('audio/')) return FileSelectType.audio;
  return null;
}

/// Receives shares from other apps over `chirp/share` (Android's share
/// sheet; see ShareChannel.kt) and hands them to [AppActions.handleShare].
abstract final class ShareIntake {
  static const _channel = MethodChannel('chirp/share');
  static bool _started = false;

  static Future<void> start() async {
    if (_started || kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'shared' && call.arguments is Map) {
        _deliver(call.arguments as Map);
      }
    });
    try {
      final initial = await _channel.invokeMethod<Map<Object?, Object?>>(
        'initialShare',
      );
      if (initial != null) _deliver(initial);
    } catch (e) {
      if (kDebugMode) print('Share intake failed: $e');
    }
  }

  static void _deliver(Map<Object?, Object?> map) {
    final payload = SharedPayload.fromMap(map);
    if (!payload.isEmpty) AppActions.handleShare(payload);
  }
}
