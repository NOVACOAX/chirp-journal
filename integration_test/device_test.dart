// Runs every unit test on a real phone, plus device-only checks:
//
//   flutter test integration_test/device_test.dart -d <device> \
//     --dart-define=CHIRP_TEST_SERVER=http://<mac-ip>:18080 \
//     --dart-define=CHIRP_LIVE_SERVERS=https://a,http://b
//
// CHIRP_TEST_SERVER must be a throwaway server in multi-user mode (tests
// create accounts). CHIRP_LIVE_SERVERS are only read.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/account_test.dart' as account;
import '../test/drive_client_test.dart' as drive_client;
import '../test/drive_sync_backend_test.dart' as drive_sync_backend;
import '../test/hive_migration_test.dart' as hive_migration;
import '../test/home_pinned_test.dart' as home_pinned;
import '../test/home_rows_test.dart' as home_rows;
import '../test/image_sampling_test.dart' as image_sampling;
import '../test/journal_crypto_test.dart' as journal_crypto;
import '../test/journal_import_test.dart' as journal_import;
import '../test/nib_mascot_test.dart' as nib_mascot;
import '../test/notification_planner_test.dart' as notification_planner;
import '../test/quill_json_test.dart' as quill_json;
import '../test/search_index_test.dart' as search_index;
import '../test/server_sync_integration_test.dart' as server_sync_integration;
import '../test/sync_engine_test.dart' as sync_engine;
import '../test/theme_settings_test.dart' as theme_settings;
import '../test/tombstone_test.dart' as tombstone;
import 'device_checks.dart' as device_checks;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  group('account', account.main);
  group('drive_client', drive_client.main);
  group('drive_sync_backend', drive_sync_backend.main);
  group('hive_migration', hive_migration.main);
  group('home_pinned', home_pinned.main);
  group('home_rows', home_rows.main);
  group('image_sampling', image_sampling.main);
  group('journal_crypto', journal_crypto.main);
  group('journal_import', journal_import.main);
  group('nib_mascot', nib_mascot.main);
  group('notification_planner', notification_planner.main);
  group('quill_json', quill_json.main);
  group('search_index', search_index.main);
  group('server_sync_integration', server_sync_integration.main);
  group('sync_engine', sync_engine.main);
  group('theme_settings', theme_settings.main);
  group('tombstone', tombstone.main);
  group('device', device_checks.main);
}
