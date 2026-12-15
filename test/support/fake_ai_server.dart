import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/services/ai/server_ai.dart';
import 'package:chirp_journal/services/sync/server_client.dart';

/// A Chirp server with AI, on a real port.
class FakeAiServer {
  FakeAiServer._(this._server) {
    url;
    _server.listen(_handle, onError: (_) {});
  }

  static Future<FakeAiServer> start() async =>
      FakeAiServer._(await HttpServer.bind('127.0.0.1', 0));

  final HttpServer _server;
  late final url = Uri.parse('http://127.0.0.1:${_server.port}');

  bool hasAi = true;

  /// What a chat answers, as raw bytes: one write each.
  List<List<int>> writes = events([
    {'text': 'Hi'},
    {'text': ' there'},
    {'done': true},
  ]);

  /// Keeps a chat open after [writes].
  bool keepOpen = false;

  /// This many requests are answered 429 first.
  int busy = 0;
  int status = 200;

  final requests = <({String path, String body, String? auth})>[];

  /// Chats the phone hung up on.
  int hungUp = 0;

  Iterable<String> bodies(String path) =>
      requests.where((r) => r.path == path).map((r) => r.body);

  static List<List<int>> events(List<Object> list) => [
    for (final e in list) utf8.encode('data: ${jsonEncode(e)}\n\n'),
  ];

  ServerSession session({String username = 'ana', Uri? url}) => ServerSession(
    url: url ?? this.url,
    username: username,
    token: 'tok',
    journalKey: const [1],
  );

  ServerAi ai({ServerSession? Function()? session}) => ServerAi(
    session: session ?? this.session,
    busyWait: const Duration(milliseconds: 5),
  );

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest r) async {
    final path = r.uri.path;
    final body = await utf8.decodeStream(r);
    requests.add((
      path: path,
      body: body,
      auth: r.headers.value('authorization'),
    ));
    Future<void> answer(int code, Object json) {
      r.response
        ..statusCode = code
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(json));
      return r.response.close();
    }

    if (path == '/v1/info') {
      return answer(200, {
        'name': 'chirp-journal-server',
        'features': [if (hasAi) 'ai'],
      });
    }
    if (busy > 0) {
      busy--;
      return answer(429, {'error': 'busy', 'message': 'Busy.'});
    }
    if (status != 200) {
      return answer(status, {'error': 'ai_unavailable', 'message': 'Down.'});
    }
    if (path == '/v1/ai/embed') {
      final texts = (jsonDecode(body) as Map)['texts'] as List;
      return answer(200, {
        'vectors': [
          for (final _ in texts) [0.6, 0.8],
        ],
      });
    }
    final socket = await r.response.detachSocket(writeHeaders: false);
    socket.done.ignore();
    // * From the start: a hang-up before anyone listens goes unnoticed.
    socket.listen((_) {}, onError: (_) {}, onDone: () => hungUp++);
    socket.write(
      'HTTP/1.1 200 OK\r\ncontent-type: text/event-stream\r\n'
      'connection: close\r\n\r\n',
    );
    for (final w in writes) {
      socket.add(w);
      await socket.flush();
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    if (!keepOpen) socket.destroy();
  }
}
