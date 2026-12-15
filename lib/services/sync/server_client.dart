import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:http/http.dart' as http;

/// The server answered with an error.
class ServerException implements Exception {
  ServerException(this.status, this.code, this.message);

  final int status;
  final String code;
  final String message;

  @override
  String toString() => message;
}

/// A signed-in server account, as the phone keeps it.
class ServerSession {
  ServerSession({
    required this.url,
    required this.username,
    required this.token,
    required this.journalKey,
    this.authKey,
    this.kdf,
    this.deviceId,
  });

  final Uri url;
  final String username;
  final String token;
  final List<int> journalKey;

  /// What the password derives to, kept so the phone can tell when the
  /// Chirp (Firebase) password changed and re-key the server to match.
  /// Older sessions don't have it.
  final List<int>? authKey;
  final KdfParams? kdf;

  /// The app install the server knows this session belongs to, once it
  /// has been told (see [ServerClient.claimSession]).
  final String? deviceId;

  /// A new [token] is a new server session, which the server hasn't tied
  /// to an install yet, so [deviceId] goes unless given.
  ServerSession copyWith({
    String? token,
    List<int>? authKey,
    KdfParams? kdf,
    String? deviceId,
  }) => ServerSession(
    url: url,
    username: username,
    token: token ?? this.token,
    journalKey: journalKey,
    authKey: authKey ?? this.authKey,
    kdf: kdf ?? this.kdf,
    deviceId: deviceId ?? (token == null ? this.deviceId : null),
  );

  /// Whether this account uses [email] as its username (the server
  /// compares usernames without case).
  bool isFor(String? email) =>
      email != null && username.toLowerCase() == email.trim().toLowerCase();

  Map<String, Object> toJson() => {
    'url': '$url',
    'username': username,
    'token': token,
    'journalKey': base64.encode(journalKey),
    if (authKey != null) 'authKey': base64.encode(authKey!),
    if (kdf != null) 'salt': base64.encode(kdf!.salt),
    if (kdf != null) 'iterations': kdf!.iterations,
    if (deviceId != null) 'deviceId': deviceId!,
  };

  static ServerSession? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final url = Uri.tryParse('${raw['url']}');
    final username = raw['username'], token = raw['token'];
    final key = raw['journalKey'];
    if (url == null || username is! String || token is! String) return null;
    if (key is! String) return null;
    final authKey = raw['authKey'], salt = raw['salt'];
    final iterations = raw['iterations'], deviceId = raw['deviceId'];
    return ServerSession(
      url: url,
      username: username,
      token: token,
      journalKey: base64.decode(key),
      authKey: authKey is String ? base64.decode(authKey) : null,
      kdf: salt is String && iterations is int
          ? KdfParams(salt: base64.decode(salt), iterations: iterations)
          : null,
      deviceId: deviceId is String ? deviceId : null,
    );
  }
}

/// What `/v1/info` says.
class ServerInfo {
  ServerInfo(this.json);

  final Map<String, dynamic> json;

  bool get signupOpen => json['signupOpen'] == true;
  bool get signupNeedsCode => json['signupNeedsCode'] == true;
  String get mode => '${json['mode']}';

  /// Whether the server keeps locked entries from API keys that may not
  /// read them, so records must say whether they are locked.
  bool get hidesLockedRecords =>
      (json['features'] as List?)?.contains('locked-records') ?? false;

  /// Whether the server runs models for phones that can't (`/v1/ai`).
  bool get hasAi => (json['features'] as List?)?.contains('ai') ?? false;
}

/// Turns what the user typed into the server's base URL. A bare host gets
/// `https://`.
Uri parseServerUrl(String input) {
  var text = input.trim();
  if (text.isEmpty) throw const FormatException('Enter the server address.');
  if (!text.contains('://')) text = 'https://$text';
  final uri = Uri.tryParse(text);
  if (uri == null ||
      uri.host.isEmpty ||
      (uri.scheme != 'https' && uri.scheme != 'http')) {
    throw const FormatException('That is not a web address.');
  }
  final path = uri.path.endsWith('/')
      ? uri.path.substring(0, uri.path.length - 1)
      : uri.path;
  return uri.replace(path: path, query: null, fragment: null);
}

/// Whether [url] is plain HTTP to somewhere other than this network.
bool isInsecureRemote(Uri url) {
  if (url.scheme == 'https') return false;
  final host = url.host;
  if (host == 'localhost' || host.endsWith('.local')) return false;
  final ip = InternetAddress.tryParse(host);
  if (ip == null) return true;
  if (ip.isLoopback || ip.isLinkLocal) return false;
  final b = ip.rawAddress;
  if (ip.type == InternetAddressType.IPv4) {
    return !(b[0] == 10 ||
        (b[0] == 172 && b[1] >= 16 && b[1] < 32) ||
        (b[0] == 192 && b[1] == 168) ||
        (b[0] == 100 && b[1] >= 64 && b[1] < 128)); // * Tailscale/CGNAT.
  }
  return (b[0] & 0xfe) != 0xfc; // * fc00::/7 is private.
}

/// HTTP calls to a Chirp Journal server (see the server's `openapi.yaml`).
class ServerClient {
  ServerClient(
    this.baseUrl, {
    http.Client? client,
    this.token,
    this.timeout = const Duration(seconds: 60),
  }) : _http = client ?? http.Client();

  final Uri baseUrl;
  final http.Client _http;
  String? token;
  final Duration timeout;

  void close() => _http.close();

  Uri _uri(String path, [Map<String, String>? query]) =>
      baseUrl.replace(path: '${baseUrl.path}$path', queryParameters: query);

  Map<String, String> get _auth => {
    if (token != null) HttpHeaders.authorizationHeader: 'Bearer $token',
  };

  Future<http.Response> _send(
    String method,
    String path, {
    Object? json,
    Map<String, String>? query,
    Set<int> ok = const {200, 201, 204},
  }) async {
    final request = http.Request(method, _uri(path, query))
      ..headers.addAll(_auth);
    if (json != null) {
      request.headers[HttpHeaders.contentTypeHeader] = 'application/json';
      request.body = jsonEncode(json);
    }
    final response = await http.Response.fromStream(
      await _http.send(request).timeout(timeout),
    );
    if (!ok.contains(response.statusCode)) throw _error(response);
    return response;
  }

  ServerException _error(http.Response response) {
    try {
      final json = jsonDecode(response.body);
      if (json is Map && json['error'] is String) {
        return ServerException(
          response.statusCode,
          json['error'] as String,
          '${json['message'] ?? json['error']}',
        );
      }
    } on FormatException {
      // * Not JSON: probably not a Chirp Journal server.
    }
    return ServerException(
      response.statusCode,
      'http_${response.statusCode}',
      'The server answered HTTP ${response.statusCode}.',
    );
  }

  Map<String, dynamic> _json(http.Response response) =>
      jsonDecode(response.body) as Map<String, dynamic>;

  // ── Accounts ─────────────────────────────────────────────────────────────

  Future<ServerInfo> info() async {
    final http.Response response;
    try {
      response = await _send('GET', '/v1/info');
    } on ServerException catch (e) {
      if (e.status == 404) {
        throw ServerException(
          404,
          'not_chirp',
          'No Chirp Journal server there.',
        );
      }
      rethrow;
    }
    final json = _json(response);
    if (json['name'] != 'chirp-journal-server') {
      throw ServerException(0, 'not_chirp', 'No Chirp Journal server there.');
    }
    return ServerInfo(json);
  }

  Future<KdfParams> params(String username) async {
    final json = _json(
      await _send('GET', '/v1/auth/params', query: {'username': username}),
    );
    return KdfParams(
      salt: base64.decode(json['salt'] as String),
      iterations: json['iterations'] as int,
    );
  }

  /// Creates an account with a new journal key and signs in.
  Future<ServerSession> register({
    required String username,
    required String password,
    required String deviceName,
    String? deviceId,
    String? signupCode,
  }) async {
    final params = KdfParams.generate();
    final keys = await derivePasswordKeys(password, params);
    final journalKey = randomBytes(32);
    final json = _json(
      await _send(
        'POST',
        '/v1/auth/register',
        json: {
          'username': username,
          'authKey': base64.encode(keys.authKey),
          'salt': base64.encode(params.salt),
          'iterations': params.iterations,
          'wrappedKey': await wrapJournalKey(keys.unlockKey, journalKey),
          'deviceName': deviceName,
          if (deviceId != null) 'deviceId': deviceId,
          if (signupCode != null && signupCode.isNotEmpty)
            'signupCode': signupCode,
        },
      ),
    );
    token = json['token'] as String;
    return ServerSession(
      url: baseUrl,
      username: username,
      token: token!,
      journalKey: journalKey,
      authKey: keys.authKey,
      kdf: params,
    );
  }

  /// Signs in and unlocks the journal key.
  Future<ServerSession> login({
    required String username,
    required String password,
    required String deviceName,
    String? deviceId,
  }) async {
    final kdf = await params(username);
    final keys = await derivePasswordKeys(password, kdf);
    final json = _json(
      await _send(
        'POST',
        '/v1/auth/login',
        json: {
          'username': username,
          'authKey': base64.encode(keys.authKey),
          'deviceName': deviceName,
          if (deviceId != null) 'deviceId': deviceId,
        },
      ),
    );
    final List<int> journalKey;
    try {
      journalKey = await unwrapJournalKey(
        keys.unlockKey,
        json['wrappedKey'] as String,
      );
    } on SecretBoxAuthenticationError {
      throw ServerException(
        0,
        'bad_key',
        'The server sent a key that '
            "doesn't match this password.",
      );
    }
    token = json['token'] as String;
    return ServerSession(
      url: baseUrl,
      username: json['username'] as String? ?? username,
      token: token!,
      journalKey: journalKey,
      authKey: keys.authKey,
      kdf: kdf,
    );
  }

  /// Signs in again with the auth key [old] kept, for when the password
  /// that made it is no longer known (it was changed elsewhere). The
  /// journal key comes from [old], not the server.
  Future<ServerSession> loginWithAuthKey(
    ServerSession old, {
    required String deviceName,
    String? deviceId,
  }) async {
    final authKey = old.authKey;
    if (authKey == null) {
      throw ServerException(0, 'no_auth_key', 'Sign in with your password.');
    }
    final json = _json(
      await _send(
        'POST',
        '/v1/auth/login',
        json: {
          'username': old.username,
          'authKey': base64.encode(authKey),
          'deviceName': deviceName,
          if (deviceId != null) 'deviceId': deviceId,
        },
      ),
    );
    token = json['token'] as String;
    return old.copyWith(token: token);
  }

  Future<void> logout() async {
    await _send('POST', '/v1/auth/logout', ok: {204, 401});
  }

  /// Tells the server this session is app install [deviceId], called
  /// [deviceName]. The server ends the install's other sessions, left by
  /// earlier sign-ins. Returns false when the server can't do this yet.
  Future<bool> claimSession(String deviceId, String deviceName) async {
    final r = await _send(
      'PUT',
      '/v1/auth/session',
      json: {'deviceId': deviceId, 'deviceName': deviceName},
      ok: {204, 404, 405},
    );
    return r.statusCode == 204;
  }

  /// Re-wraps the same journal key under [newPassword]. The server signs
  /// out every other session; this one stays.
  Future<ServerSession> changePassword(
    ServerSession session, {
    required List<int> currentAuthKey,
    required String newPassword,
  }) async {
    final kdf = KdfParams.generate();
    final keys = await derivePasswordKeys(newPassword, kdf);
    await _send(
      'PUT',
      '/v1/auth/password',
      json: {
        'currentAuthKey': base64.encode(currentAuthKey),
        'authKey': base64.encode(keys.authKey),
        'salt': base64.encode(kdf.salt),
        'iterations': kdf.iterations,
        'wrappedKey': await wrapJournalKey(keys.unlockKey, session.journalKey),
      },
      ok: {204},
    );
    return session.copyWith(authKey: keys.authKey, kdf: kdf);
  }

  /// Deletes the account and everything it stores on the server.
  Future<void> deleteAccount(List<int> authKey) async {
    await _send(
      'POST',
      '/v1/account/delete',
      json: {'authKey': base64.encode(authKey)},
      ok: {204},
    );
  }

  /// The app's sealed profile, or null when none is stored.
  Future<String?> profile() async =>
      _json(await _send('GET', '/v1/profile'))['data'] as String?;

  Future<void> putProfile(String? sealed) async {
    await _send('PUT', '/v1/profile', json: {'data': sealed}, ok: {204});
  }

  // ── Records ──────────────────────────────────────────────────────────────

  Future<({List<Map<String, dynamic>> records, String cursor, bool more})>
  records(String? since) async {
    final json = _json(
      await _send(
        'GET',
        '/v1/records',
        query: {if (since != null) 'since': since},
      ),
    );
    return (
      records: (json['records'] as List).cast<Map<String, dynamic>>(),
      cursor: json['cursor'] as String,
      more: json['more'] == true,
    );
  }

  /// [locked] is the only thing about an entry the server sees: API keys
  /// that may not read locked entries don't get them.
  Future<void> putRecord(
    String id,
    int updatedAt,
    String data, {
    required bool locked,
  }) => _send(
    'PUT',
    '/v1/records/$id',
    json: {'updatedAt': updatedAt, 'data': data, 'locked': locked},
  );

  Future<void> deleteRecord(String id) => _send('DELETE', '/v1/records/$id');

  // ── Media ────────────────────────────────────────────────────────────────

  Future<bool> hasMedia(String id) async =>
      (await _send('HEAD', '/v1/media/$id', ok: {200, 404})).statusCode == 200;

  Future<List<Map<String, dynamic>>> listMedia() async =>
      (_json(await _send('GET', '/v1/media'))['media'] as List)
          .cast<Map<String, dynamic>>();

  /// Streams [file] up, so large videos are never held in memory.
  Future<void> putMedia(String id, File file, String meta) async {
    final request = http.StreamedRequest('PUT', _uri('/v1/media/$id'))
      ..headers.addAll(_auth)
      ..headers[HttpHeaders.contentTypeHeader] = 'application/octet-stream'
      ..headers['x-chirp-meta'] = meta
      ..contentLength = await file.length();
    final sending = _http.send(request);
    file.openRead().listen(
      request.sink.add,
      onError: request.sink.addError,
      onDone: request.sink.close,
      cancelOnError: true,
    );
    final response = await http.Response.fromStream(await sending);
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw _error(response);
    }
  }

  /// Streams media [id] into [target]. Throws [ServerException] with 404
  /// when the server doesn't have it.
  Future<void> getMedia(String id, File target) async {
    final request = http.Request('GET', _uri('/v1/media/$id'))
      ..headers.addAll(_auth);
    final response = await _http.send(request).timeout(timeout);
    if (response.statusCode != 200) {
      throw _error(await http.Response.fromStream(response));
    }
    final sink = target.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.stream.timeout(timeout)) {
        sink.add(chunk);
        received += chunk.length;
      }
    } finally {
      await sink.close();
    }
    final expected = response.contentLength;
    if (expected != null && received != expected) {
      throw ServerException(0, 'incomplete', 'The download was cut short.');
    }
  }

  Future<void> deleteMedia(String id) => _send('DELETE', '/v1/media/$id');

  // ── Devices ──────────────────────────────────────────────────────────────

  Future<void> putDevice(String id, String name, DateTime lastSyncAt) => _send(
    'PUT',
    '/v1/devices/$id',
    json: {'name': name, 'lastSyncAt': lastSyncAt.toUtc().toIso8601String()},
  );

  /// Forgets device [id]. Older servers can't; that's fine.
  Future<void> deleteDevice(String id) =>
      _send('DELETE', '/v1/devices/$id', ok: {204, 404, 405});

  Future<List<Map<String, dynamic>>> devices() async =>
      (_json(await _send('GET', '/v1/devices'))['devices'] as List)
          .cast<Map<String, dynamic>>();

  // ── AI ───────────────────────────────────────────────────────────────────

  /// The server sends something at least every second while it works.
  static const aiSilence = Duration(seconds: 30);

  /// The server's reply to a chat, piece by piece. Throws when it ends
  /// before the server says it's done. [close] stops it.
  Future<Stream<String>> aiChat(
    List<Map<String, String>> messages,
    int maxTokens,
  ) async {
    final request = http.Request('POST', _uri('/v1/ai/chat'))
      ..headers.addAll(_auth)
      ..headers[HttpHeaders.contentTypeHeader] = 'application/json'
      ..body = jsonEncode({'messages': messages, 'maxTokens': maxTokens});
    final response = await _http.send(request).timeout(aiSilence);
    if (response.statusCode != 200) {
      throw _error(await http.Response.fromStream(response));
    }
    return _aiPieces(response.stream.timeout(aiSilence));
  }

  static Stream<String> _aiPieces(Stream<List<int>> bytes) async* {
    final lines = bytes.transform(utf8.decoder).transform(const LineSplitter());
    await for (final line in lines) {
      if (!line.startsWith('data: ')) continue;
      final event = jsonDecode(line.substring(6)) as Map<String, dynamic>;
      if (event['text'] case final String text) yield text;
      if (event['done'] == true) return;
      if (event['error'] case final String code) {
        throw ServerException(0, code, "The server's AI stopped.");
      }
    }
    throw ServerException(0, 'cut_off', 'The connection was lost.');
  }

  /// A normalized vector for each of [texts], in order.
  Future<List<Float32List>> aiEmbed(List<String> texts) async {
    final json = _json(
      await _send('POST', '/v1/ai/embed', json: {'texts': texts}),
    );
    return [
      for (final v in json['vectors'] as List)
        Float32List.fromList([
          for (final x in v as List) (x as num).toDouble(),
        ]),
    ];
  }
}

/// The result of [checkServer]: can this phone reach the server, and is the
/// sign-in still good.
class ServerCheck {
  ServerCheck({
    required this.url,
    this.info,
    this.latency,
    this.signedIn,
    this.error,
  });

  final Uri url;
  final ServerInfo? info;
  final Duration? latency;

  /// Null when no session was checked.
  final bool? signedIn;

  /// Why the server couldn't be reached, for the user.
  final String? error;

  bool get reachable => info != null;
  bool get secure => url.scheme == 'https';
  String get version => '${info?.json['version'] ?? '?'}';
}

/// Contacts the server at [url] and, with [token], checks the session too.
/// Never throws: problems come back in [ServerCheck.error].
Future<ServerCheck> checkServer(
  Uri url, {
  String? token,
  http.Client? client,
  Duration timeout = const Duration(seconds: 10),
}) async {
  final api = ServerClient(url, client: client, token: token, timeout: timeout);
  final watch = Stopwatch()..start();
  try {
    final info = await api.info();
    final latency = watch.elapsed;
    bool? signedIn;
    if (token != null) {
      try {
        await api.devices();
        signedIn = true;
      } on ServerException catch (e) {
        if (e.status != 401) rethrow;
        signedIn = false;
      }
    }
    return ServerCheck(
      url: url,
      info: info,
      latency: latency,
      signedIn: signedIn,
    );
  } catch (e) {
    return ServerCheck(url: url, error: describeServerError(e, url));
  } finally {
    api.close();
  }
}

/// A short reason to show the user for [error] while talking to [url].
String describeServerError(Object error, Uri url) {
  if (error is ServerException) return error.message;
  if (error is TimeoutException) {
    return "${url.host} didn't answer in time. Is the server running, and is "
        'this phone on the same network (or Tailscale)?';
  }
  if (error is HandshakeException || error is TlsException) {
    return "${url.host}'s HTTPS certificate isn't trusted.";
  }
  if (error is SocketException || error is http.ClientException) {
    final text = '$error';
    if (text.contains('Failed host lookup') ||
        text.contains('nodename nor servname')) {
      return "Couldn't find ${url.host}. Check the address, or turn on "
          'Tailscale if it is a .ts.net address.';
    }
    if (text.contains('Connection refused')) {
      return '${url.host} refused the connection. Check the port.';
    }
    if (text.contains('Insecure HTTP') || text.contains('not permitted')) {
      return 'This phone blocks plain HTTP. Use the https:// address.';
    }
    return "Couldn't connect to ${url.host}.";
  }
  if (error is FormatException) return 'No Chirp Journal server there.';
  return 'Something went wrong: $error';
}
