import 'package:get/get.dart';
import 'auto_backup.dart';
import 'controllers.dart';

/// The `AuthBinding` class sets up dependencies for `AppDataController` and `UserController` with
/// permanent instances in a Dart GetX project.
class AuthBinding extends Bindings {
  @override
  void dependencies() {
    Get.put<AppDataController>(AppDataController(), permanent: true);
    Get.put<UserController>(UserController(), permanent: true);
    Get.put<AutoBackupService>(AutoBackupService(), permanent: true);
  }
}
