import 'package:chirp_journal/services/ai/ai_downloads.dart';
import 'package:chirp_journal/services/ai/ai_indexer.dart';
import 'package:chirp_journal/services/ai/ai_service.dart';
import 'package:chirp_journal/services/ai/server_ai.dart';
import 'package:chirp_journal/services/dictation.dart';
import 'package:flutter/foundation.dart';
import 'package:get_storage/get_storage.dart';

/// Settings › AI, kept on this phone (GetStorage).
abstract final class AiSettings {
  static Map<String, Object?>? _memory;

  @visibleForTesting
  static void useMemoryStore() => _memory = {};

  static T _read<T>(String key, T fallback) {
    final v = _memory != null ? _memory![key] : GetStorage().read(key);
    return v is T ? v : fallback;
  }

  static void _write(String key, Object? value) {
    if (_memory != null) {
      _memory![key] = value;
    } else {
      GetStorage().write(key, value);
    }
  }

  /// Use AI (on this phone, or the writer's server). Off until the writer opts in.
  static bool get enabled => _read('aiEnabled', false);
  static set enabled(bool v) => _write('aiEnabled', v);

  /// Nib may look back at past entries.
  static bool get nibReadsJournal => _read('aiNibReadsJournal', true);
  static set nibReadsJournal(bool v) => _write('aiNibReadsJournal', v);

  /// Nib keeps pages about people (personas).
  static bool get personas => _read('aiPersonas', true);
  static set personas(bool v) => _write('aiPersonas', v);

  /// Download models on mobile data too.
  static bool get mobileData => _read('aiMobileData', false);
  static set mobileData(bool v) => _write('aiMobileData', v);

  /// The server account the writer let do [use] (`ServerAiUse` name) for
  /// this phone, as [ServerAi] writes it; null when they didn't.
  static String? serverConsent(String use) =>
      _read<String?>('aiServer_$use', null);
  static void setServerConsent(String use, String? account) =>
      _write('aiServer_$use', account);

  static DictationEngine get dictationEngine {
    final name = _read<String?>('aiDictationEngine', null);
    return DictationEngine.values.firstWhere(
      (e) => e.name == name,
      orElse: () => DictationEngine.automatic,
    );
  }

  static set dictationEngine(DictationEngine e) =>
      _write('aiDictationEngine', e.name);
}

/// Turns AI on or off. Off stops downloads (deleting what was half done),
/// unloads every model, hides every AI feature and forgets what the server
/// was allowed to do.
Future<void> setAiEnabled(bool on) async {
  AiSettings.enabled = on;
  if (on) return;
  ServerAi.instance.clear();
  final stopping = AiIndexer.instance.stop();
  await AiDownloads.instance.cancelAll(deletePartial: true);
  await AiService.instance.shutDown();
  await stopping;
}
