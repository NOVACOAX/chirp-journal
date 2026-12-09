import 'package:get/get.dart';
import 'sync/sync_service.dart';
import 'controllers.dart';

/// The `AuthBinding` class sets up dependencies for `AppDataController` and `UserController` with
/// permanent instances in a Dart GetX project.
class AuthBinding extends Bindings {
  @override
  void dependencies() {
    Get.put<AppDataController>(AppDataController(), permanent: true);
    Get.put<UserController>(UserController(), permanent: true);
    Get.put<SyncService>(SyncService(), permanent: true);
  }
}
