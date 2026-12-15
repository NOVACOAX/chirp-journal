import 'dart:async';

import 'package:chirp_journal/services/ai/ai_backend.dart';
import 'package:chirp_journal/services/ai/ai_models.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/services/sync/server_client.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';

/// What the writer may let their server do for this phone. Each is asked
/// for on its own.
enum ServerAiUse {
  /// Nib's replies: the server sees the chat and what Nib recalls for it.
  nib,

  /// Smart search: the server sees every entry's text once.
  search;

  static ServerAiUse of(AiTier tier) => tier == AiTier.nib ? nib : search;
}

/// AI on the writer's own Chirp server, for phones that can't run it.
/// Callers go through [AiService], which decides between phone and server.
class ServerAi {
  ServerAi({
    ServerSession? Function()? session,
    ServerClient Function(ServerSession session)? client,
    this.busyWait = const Duration(seconds: 2),
  }) : _session = session ?? _syncSession,
       _client = client ?? ((s) => ServerClient(s.url, token: s.token));

  static ServerAi? _instance;
  static ServerAi get instance => _instance ??= ServerAi();
  static set instance(ServerAi s) => _instance = s;

  static ServerSession? _syncSession() => Get.isRegistered<SyncService>()
      ? SyncService.instance.serverSession.value
      : null;

  final ServerSession? Function() _session;
  final ServerClient Function(ServerSession) _client;

  /// How long to wait when the server is still busy with this account's
  /// last request (it takes a moment to notice a chat was stopped).
  final Duration busyWait;

  ServerClient? _chatting;

  /// The server's address as the writer knows it, or null when signed out.
  String? get host {
    final url = _session()?.url;
    if (url == null) return null;
    return url.hasPort ? '${url.host}:${url.port}' : url.host;
  }

  /// Consent belongs to one account on one server.
  static String _key(ServerSession s) => '${s.url}|${s.username.toLowerCase()}';

  /// Whether the writer let the server they're signed in to do [use].
  bool allowed(ServerAiUse use) {
    final s = _session();
    return s != null && AiSettings.serverConsent(use.name) == _key(s);
  }

  void allow(ServerAiUse use) {
    final s = _session();
    if (s != null) AiSettings.setServerConsent(use.name, _key(s));
  }

  void disallow(ServerAiUse use) => AiSettings.setServerConsent(use.name, null);

  /// Forgets every consent (AI switched off).
  void clear() => ServerAiUse.values.forEach(disallow);

  /// Whether a phone that can't run a tier because of [support] is one the
  /// server is for. Too little free space is the writer's to fix.
  static bool isFor(TierSupport support) =>
      support == TierSupport.needsRam || support == TierSupport.needsArm64;

  /// Whether the server they're signed in to has AI, over a connection
  /// nobody in between can read.
  Future<bool> offered() async {
    final s = _session();
    if (s == null || isInsecureRemote(s.url)) return false;
    final client = _client(s);
    try {
      return (await client.info().timeout(const Duration(seconds: 6))).hasAi;
    } catch (e) {
      debugPrint('Could not ask the server about AI: ${e.runtimeType}');
      return false;
    } finally {
      client.close();
    }
  }

  ServerSession _allowedSession(ServerAiUse use) {
    final s = _session();
    if (s == null || !allowed(use) || isInsecureRemote(s.url)) {
      throw AiBackendError('the server may not do this');
    }
    return s;
  }

  Future<T> _whenFree<T>(Future<T> Function() action) async {
    for (var tries = 0; ; tries++) {
      try {
        return await action();
      } on ServerException catch (e) {
        if (e.code != 'busy' || tries == 3) rethrow;
        await Future<void>.delayed(busyWait);
      }
    }
  }

  /// The reply to [messages], piece by piece. Ends early and quietly on
  /// [stop], with an error when the connection drops.
  Stream<String> chat(List<ChatMessage> messages, int maxTokens) async* {
    stop();
    final client = _chatting = _client(_allowedSession(ServerAiUse.nib));
    try {
      final pieces = await _whenFree(
        () => client.aiChat([for (final m in messages) m.toJson()], maxTokens),
      );
      // * Not yield*: that would hand errors on without the catch below.
      await for (final piece in pieces) {
        yield piece;
      }
    } catch (_) {
      // * Closing the connection is how a chat is stopped.
      if (identical(_chatting, client)) rethrow;
    } finally {
      client.close();
      if (identical(_chatting, client)) _chatting = null;
    }
  }

  /// Stops the running chat: hanging up stops the server's model.
  void stop() {
    final client = _chatting;
    _chatting = null;
    client?.close();
  }

  Future<Float32List> embed(String text) async {
    final client = _client(_allowedSession(ServerAiUse.search));
    try {
      final cut = text.length > maxText ? text.substring(0, maxText) : text;
      return (await _whenFree(() => client.aiEmbed([cut]))).single;
    } finally {
      client.close();
    }
  }

  /// The longest text the server takes; its model reads less than that.
  static const maxText = 8000;
}
