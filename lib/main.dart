import 'dart:async';
import 'dart:isolate';

import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/config/local_auth.dart';
import 'package:client_information/client_information.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:chirp_journal/services/home_widget_sync.dart';
import 'package:chirp_journal/services/share_intake.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:get/get.dart';
import 'package:get_storage/get_storage.dart';
import 'package:hive_flutter/hive_flutter.dart';
// import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:chirp_journal/config/firebase_options.dart';
import 'package:chirp_journal/config/quick_actions.dart';
import 'package:chirp_journal/models/app_data_model.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/account.dart';
import 'package:chirp_journal/models/user_model.dart';
import 'package:chirp_journal/screens/main_wrapper.dart';
import 'package:chirp_journal/services/binding.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/services/notifications.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/shared/theme_settings.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:quick_actions/quick_actions.dart';
import 'package:shared_preferences/shared_preferences.dart';
// import 'package:chirp_journal/config/firebase_messaging.dart';

Future<void> main() async {
  WidgetsBinding widgetsBinding = WidgetsFlutterBinding.ensureInitialized();
  FlutterNativeSplash.preserve(widgetsBinding: widgetsBinding);
  SystemChrome.setEnabledSystemUIMode(
    SystemUiMode.manual,
    overlays: [SystemUiOverlay.bottom, SystemUiOverlay.top],
  );
  Animate.restartOnHotReload = true;

  await GetStorage.init();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  if (!kDebugMode) {
    // * Pass all uncaught "fatal" errors from the framework to Crashlytics
    FlutterError.onError = (errorDetails) {
      FirebaseCrashlytics.instance.recordFlutterFatalError(errorDetails);
    };
    // * Pass all uncaught asynchronous errors that aren't handled by the Flutter framework to Crashlytics
    PlatformDispatcher.instance.onError = (error, stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      return true;
    };
    // * To catch errors that happen outside of the Flutter context, install an error listener on the current Isolate
    Isolate.current.addErrorListener(
      RawReceivePort((pair) async {
        final List<dynamic> errorAndStacktrace = pair;
        await FirebaseCrashlytics.instance.recordError(
          errorAndStacktrace.first,
          errorAndStacktrace.last,
          fatal: true,
        );
      }).sendPort,
    );
  }

  // await FirebaseAppCheck.instance.activate(
  //   // webRecaptchaSiteKey: 'recaptcha-v3-site-key',
  //   // * Set androidProvider to `AndroidProvider.debug`
  //   androidProvider: AndroidProvider.debug,
  // );
  clientInformation = await ClientInformation.fetch();

  // * Pick photos and videos with Android's photo picker on every version. It
  // * needs no permission; the app holds no READ_MEDIA_IMAGES or _VIDEO.
  final imagePicker = ImagePickerPlatform.instance;
  if (imagePicker is ImagePickerAndroid) {
    imagePicker.useAndroidPhotoPicker = true;
  }

  // * Initialize Quick Actions
  // * Home-screen shortcuts. A shortcut that launched the app waits in
  // * AppActions until the journal is open.
  setQuickActions(const QuickActions());
  // * The Android capture widget's buttons take the same path.
  unawaited(HomeWidgetSync.start());
  // * Text and media other apps share to Chirp (Android).
  unawaited(ShareIntake.start());

  // final firebaseMessagingService = FirebaseMessagingService();
  // await firebaseMessagingService.initialize();
  await Hive.initFlutter();
  Hive.registerAdapter(AppDataAdapter());
  appDataBox = await openAppDataBox();
  Hive.registerAdapter(UserModelAdapter());
  Hive.registerAdapter(JournalModelAdapter());

  sharedPreferences = await SharedPreferences.getInstance();
  // * Before any screen or controller asks who is signed in.
  await Get.putAsync(() => AccountService().init(), permanent: true);
  // * Apply the saved theme on the first frame instead of after a flash.
  themeSettings.value = ThemeSettings.fromAppData(
    appDataBox.get('user_data') ?? AppData(),
  );
  await NotificationService.instance.init();
  final bool? appSecurity = sharedPreferences.getBool('appSecurity');

  // ignore: unrelated_type_equality_checks
  if (appSecurity == true) {
    await PerformAppAuthentication.authenticate();
  }
  FlutterNativeSplash.remove();
  debugRepaintRainbowEnabled = false;
  runApp(const MyApp());
}

/// Opens the app-settings box. If its contents can't be read (for example a
/// record written by an incompatible build), the box is rebuilt from defaults
/// rather than crashing on every launch. It holds only settings and backup
/// bookkeeping; journal entries live in per-user boxes and are untouched.
Future<Box<AppData>> openAppDataBox() async {
  try {
    return await Hive.openBox<AppData>('AppData');
  } catch (error, stack) {
    if (!kDebugMode) {
      await FirebaseCrashlytics.instance.recordError(
        error,
        stack,
        reason: 'AppData box unreadable; resetting to defaults',
      );
    }
    await Hive.deleteBoxFromDisk('AppData');
    return Hive.openBox<AppData>('AppData');
  }
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  static final AuthBinding _binding = AuthBinding();

  // * This widget is the root of your application.
  @override
  Widget build(BuildContext context) {
    // * The phone's palette (Android 12+), or null where there is none.
    return DynamicColorBuilder(
      builder: (ColorScheme? systemLight, ColorScheme? _) {
        return Obx(() {
          final settings = themeSettings.value;
          final (light, dark) = resolveColorSchemes(settings, systemLight);
          return GetMaterialApp(
            localizationsDelegates:
                FlutterQuillLocalizations.localizationsDelegates,
            theme: AppFunctions().updateLightThemeData(light),
            darkTheme: AppFunctions().updateDarkThemeData(dark),
            themeMode: settings.mode,
            initialBinding: _binding,
            navigatorKey: Get.key,
            debugShowCheckedModeBanner: true,
            showPerformanceOverlay: false,
            getPages: RouteClass.routes,
            home: const MainWrapper(),
            // * Any touch restarts the vault's idle lock timer.
            builder: (context, child) => Listener(
              behavior: HitTestBehavior.translucent,
              onPointerDown: (_) => VaultService.instance.touch(),
              child: child,
            ),
          );
        });
      },
    );
  }
}
