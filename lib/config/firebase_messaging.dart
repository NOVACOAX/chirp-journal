// ignore_for_file: unused_local_variable

import 'dart:convert';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // * If you're going to use other Firebase services in the background, such as Firestore,
  // * make sure you call `initializeApp` before using other Firebase services.
  // await Firebase.initializeApp();
  if (kDebugMode) {
    print("Got a message whilst in the background!");
  }
}

class FirebaseMessagingService {
  final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
      FlutterLocalNotificationsPlugin();

  final _androidChannel = const AndroidNotificationChannel(
    // * The id must not change: Android keys the user's channel settings to it.
    'MAJChannel_id_3',
    'Chirp Journal',
    importance: Importance.high,
  );

  Future<void> initialize() async {
    await requestPermission();
    await getToken();
    await initializeFLN();
    await configureCallbacks();
    // await subscribeToTopics();
  }

  Future<void> initializeFLN() async {
    const AndroidInitializationSettings initializationSettingsAndroid =
        AndroidInitializationSettings('notification_icon');
    // const IOSInitializationSettings initializationSettingsIOS =
    //     IOSInitializationSettings();
    const InitializationSettings initializationSettings =
        InitializationSettings(
          android: initializationSettingsAndroid,
          // iOS: initializationSettingsIOS,
        );
    // await flutterLocalNotificationsPlugin.initialize(initializationSettings,
    //     onSelectNotification: (payload) async {
    //   final message = RemoteMessage.fromMap(jsonDecode(payload!));
    //   _handleNotification(message);
    //   return;
    // });
    final platform = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await platform?.createNotificationChannel(_androidChannel);
    await _messaging.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
  }

  Future<void> requestPermission() async {
    NotificationSettings settings = await _messaging.requestPermission(
      alert: true,
      announcement: false,
      badge: true,
      carPlay: false,
      criticalAlert: false,
      provisional: false,
      sound: true,
    );
    if (kDebugMode) {
      print('User granted permission: ${settings.authorizationStatus}');
    }
  }

  Future<void> getToken() async {
    await _messaging.getToken().then((value) {
      // permanentLocalData.write('FCMToken', value);
    });
    // if (kDebugMode) {
    // print(
    // 'FCMToken added to storage : ${permanentLocalData.read('FCMToken')}');
    // }
  }

  // Future<void> subscribeToTopics() async {
  //   // Subscribe to any topics you want
  //   await _messaging.subscribeToTopic('topicName');
  // }

  Future<void> configureCallbacks() async {
    FirebaseMessaging.onMessage.listen((RemoteMessage message) {
      // Handle incoming messages when the app is in the foreground
      final notification = message.notification;
      bool showNotification = true;
      if (kDebugMode) {
        print('Got a message whilst in the foreground!');
      }
      final arguments = Get.arguments;
      final name = Get.currentRoute;
      String type = message.data['type'] ?? '';
      String typeID = message.data['typeID'] ?? '';

      if (notification != null) {
        AndroidNotificationDetails androidPlatformChannelSpecifics =
            AndroidNotificationDetails(
              _androidChannel.id,
              _androidChannel.name,
              importance: _androidChannel.importance,
              priority: Priority.high,
              playSound: true,
              //sound: RawResourceAndroidNotificationSound ('notification'),
            );

        if (showNotification) {
          flutterLocalNotificationsPlugin.show(
            notification.hashCode,
            notification.title,
            notification.body,
            NotificationDetails(
              android: androidPlatformChannelSpecifics,
              // iOS: const IOSNotificationDetails(),
            ),
            payload: jsonEncode(message.toMap()),
          );
        }
      }
    });
    FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

    _messaging.getInitialMessage().then(_handleNotification);
    FirebaseMessaging.onMessageOpenedApp.listen(_handleNotification);
  }

  Future<void> _handleNotification(RemoteMessage? message) async {
    if (message == null) return;
    if (message.data['type'] != null) {
      String type = message.data['type'];
      // String typeID = message.data['typeID'];
      final stopwatch = Stopwatch()..start();
      // bool conditionMet = false;

      if (stopwatch.elapsed.inSeconds > 30) {
        DialogHelper.errorSnackBar(
          top: true,
          body: 'Something went wrong! \n Could not get the $type',
        );
        return;
      }
      stopwatch.stop();
    }
  }
}
