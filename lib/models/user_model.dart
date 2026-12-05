import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hive/hive.dart';

part 'user_model.g.dart';

/// The `UserModel` class represents a user with various properties such as `id`, `userName`, `email`, `role`,
/// `displayPicture`, `fcmToken`, `driveBackup`, and `lastDriveBackup`.
@HiveType(typeId: 2)
class UserModel {
  @HiveField(0)
  String? id;
  @HiveField(1)
  String? userName;
  @HiveField(2)
  String? email;
  @HiveField(3)
  String? role = 'user';
  @HiveField(4)
  String? displayPicture;
  @HiveField(5)
  String? fcmToken;
  @HiveField(6)
  bool driveBackup = false;
  @HiveField(7)
  bool backupMedia = true;

  UserModel(
      {this.id,
      this.userName,
      this.email,
      this.role = 'user',
      this.displayPicture,
      this.fcmToken,
      this.driveBackup = false,
      this.backupMedia = true});

  /// The `UserModel.fromDocumentSnapshot` method is a constructor in the `UserModel` class that takes a
  /// `DocumentSnapshot` object as a parameter. This method is used to create a `UserModel` object from
  /// the data retrieved from a Firestore document represented by the `DocumentSnapshot`.
  UserModel.fromDocumentSnapshot({required DocumentSnapshot doc}) {
    id = doc.id;
    userName = doc.get('userName');
    email = doc.get('email');
    role = doc.data().toString().contains('role') ? doc.get('role') : 'user';
    displayPicture = doc.data().toString().contains('displayPicture')
        ? doc.get('displayPicture')
        : null;
    fcmToken =
        doc.data().toString().contains('FCMToken') ? doc.get('FCMToken') : null;
    driveBackup = doc.data().toString().contains('driveBackup')
        ? doc.get('driveBackup')
        : false;
    backupMedia = doc.data().toString().contains('backupMedia')
        ? doc.get('backupMedia')
        : true;
  }
}
