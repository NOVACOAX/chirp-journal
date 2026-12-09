import 'package:chirp_journal/services/sync/journal_crypto.dart';
import 'package:chirp_journal/services/sync/server_client.dart';
import 'package:flutter_test/flutter_test.dart';

/// Checks that only mean something on a real phone.
void main() {
  const live = String.fromEnvironment('CHIRP_LIVE_SERVERS');
  final liveServers = live.isEmpty ? const <String>[] : live.split(',');

  for (final address in liveServers) {
    test('reaches $address (read-only)', () async {
      final check = await checkServer(parseServerUrl(address));
      // ignore: avoid_print
      print(
        '$address: ${check.reachable ? 'reachable in '
                  '${check.latency!.inMilliseconds} ms, '
                  'server ${check.version}, mode ${check.info!.mode}, '
                  'signupOpen ${check.info!.signupOpen}' : check.error}',
      );
      expect(check.reachable, isTrue, reason: check.error);
    });
  }

  test('password unlock time on this phone', () async {
    final watch = Stopwatch()..start();
    await derivePasswordKeys('timing only', KdfParams.generate());
    // ignore: avoid_print
    print(
      'PBKDF2 ${KdfParams.defaultIterations} iterations: '
      '${watch.elapsedMilliseconds} ms',
    );
  });
}
