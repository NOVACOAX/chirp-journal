import 'package:chirp_journal/services/account.dart';
import 'package:flutter/cupertino.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/screens/auth/login.dart';
import 'package:chirp_journal/screens/auth/register.dart';
import 'package:chirp_journal/screens/calendar/calendar.dart';
import 'package:chirp_journal/screens/journal/journal_grid.dart';
import 'package:chirp_journal/screens/journal/journal_media_carousel.dart';
import 'package:chirp_journal/screens/home/home.dart';
import 'package:chirp_journal/screens/journal/journal_page.dart';
import 'package:chirp_journal/screens/main_wrapper.dart';
import 'package:chirp_journal/screens/moods/moods_screen.dart';
import 'package:chirp_journal/screens/nib/nib_chat_page.dart';
import 'package:chirp_journal/screens/people/people_page.dart';
import 'package:chirp_journal/screens/people/person_page.dart';
import 'package:chirp_journal/screens/settings/ai_settings.dart';
import 'package:chirp_journal/screens/settings/vault_settings.dart';
import 'package:chirp_journal/screens/clips/clips_screen.dart';
import 'package:chirp_journal/widgets/clips/movie_sheet.dart';
import 'package:chirp_journal/screens/prompts/prompts_screen.dart';
import 'package:chirp_journal/screens/rant/rant_page.dart';
import 'package:chirp_journal/screens/streaks/streaks_screen.dart';
// import 'package:chirp_journal/screens/media/media.dart';
import 'package:chirp_journal/screens/map/map_screen.dart';
import 'package:chirp_journal/screens/other/image_generation.dart';
import 'package:chirp_journal/screens/auth/welcome.dart';
import 'package:chirp_journal/screens/settings/info.dart';
import 'package:chirp_journal/screens/settings/appearance.dart';
import 'package:chirp_journal/screens/settings/sync_settings.dart';
import 'package:chirp_journal/screens/settings/import_export.dart';
import 'package:chirp_journal/screens/settings/notifications.dart';
import 'package:chirp_journal/screens/settings/settings.dart';
import 'package:chirp_journal/screens/settings/user.dart';
import 'package:chirp_journal/screens/top_level_wrapper.dart';

/// The `RouteClass` in Dart defines static routes and corresponding GetPages for a Flutter application.
class RouteClass {
  static String wrapper = '/';
  static String topLevelWrapper = '/topLevelWrapper';
  static String welcome = '/welcome';
  static String login = '/login';
  static String register = '/register';
  static String mediaCarousel = '/mediaCarousel';
  static String settings = '/settings';
  static String imageShareScreen = '/imageShareScreen';

  // static String media = '/media';
  static String journal = '/journal';
  static String home = '/home';
  static String journalGrid = '/journalGrid';
  static String calendar = '/calendar';
  static String map = '/map';
  static String search = '/search';
  static String user = '/user';
  static String backup = '/backup';
  static String appearance = '/appearance';
  static String notification = '/notification';
  static String importExport = '/importExport';
  static String info = '/info';
  static String moods = '/moods';
  static String prompts = '/prompts';
  static String clips = '/clips';
  static String vaultSettings = '/vaultSettings';
  static String aiSettings = '/aiSettings';
  static String nib = '/nib';
  static String people = '/people';
  static String person = '/person';
  static String rant = '/rant';
  static String streaks = '/streaks';

  static String getWrapperRoute() => wrapper;
  static String getTopLevelWrapperRoute() => topLevelWrapper;
  static String getWelcomeRoute() => welcome;
  static String getLoginRoute() => login;
  static String getRegisterRoute() => register;
  static String getMediaCarouselRoute() => mediaCarousel;
  static String getSettingsRoute() => settings;
  static String getImageShareScreenRoute() => imageShareScreen;

  // static String getJournalRoute() => journal;
  static String getHomeRoute() => home;
  static String getJournalGridRoute() => journalGrid;
  // static String getMediaRoute() => media;
  static String getCalendarRoute() => calendar;
  static String getMapRoute() => map;
  static String getUserRoute() => user;
  static String getBackupRoute() => backup;
  static String getAppearanceRoute() => appearance;
  static String getNotificationRoute() => notification;
  static String getImportExportRoute() => importExport;
  static String getInfoRoute() => info;
  static String getMoodsRoute() => moods;

  static List<GetPage> routes = [
    GetPage(name: wrapper, page: () => const MainWrapper()),
    GetPage(
      name: topLevelWrapper,
      page: () => const TopLevelWrapper(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
    ),
    GetPage(
      name: welcome,
      page: () => const Welcome(),
      middlewares: [AuthMiddleware(requiresAuth: false)],
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: login,
      page: () => const Login(),
      middlewares: [AuthMiddleware(requiresAuth: false)],
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: register,
      page: () => const Register(),
      middlewares: [AuthMiddleware(requiresAuth: false)],
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: mediaCarousel,
      page: () => MediaCarousel(
        mediaList: Get.arguments['mediaList'],
        title: Get.arguments['title'],
        startAt: Get.arguments['startAt'],
        showEntryButton: Get.arguments['showEntryButton'] ?? false,
      ),
      transition: Transition.fadeIn,
    ),
    GetPage(
      name: settings,
      page: () => SettingsWidget(selectedPage: Get.arguments?['selectedPage']),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.leftToRight,
    ),
    GetPage(
      name: imageShareScreen,
      page: () => ImageShareScreen(
        textController: Get.arguments['textController'],
        date: Get.arguments['date'],
        entryId: Get.arguments['entryId'],
      ),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.zoom,
    ),

    GetPage(
      name: journal,
      page: () => const JournalPage(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.fadeIn,
    ),
    // GetPage(
    //   name: media,
    //   page: () => const Media(),
    //   middlewares: [AuthMiddleware(requiresAuth: true)],
    //   transition: Transition.fadeIn,
    // ),
    GetPage(
      name: home,
      page: () => const Home(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.fadeIn,
    ),

    GetPage(
      name: journalGrid,
      page: () => JournalGrid(
        entryId: Get.arguments['entryId'],
        title: Get.arguments['title'],
        isTwoPane: Get.arguments['isTwoPane'],
      ),
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: moods,
      page: () => const MoodsScreen(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: prompts,
      page: () => const PromptsScreen(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: clips,
      page: () => const ClipsScreen(onMakeMovie: showMovieSheet),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: streaks,
      page: () => const StreaksScreen(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: vaultSettings,
      page: () => const VaultSettingsScreen(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.rightToLeft,
    ),
    GetPage(
      name: rant,
      page: () => RantPage(entryId: Get.arguments as String? ?? ''),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.fadeIn,
    ),
    GetPage(
      name: calendar,
      page: () => const Calendar(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.fadeIn,
    ),
    GetPage(
      name: map,
      page: () => const MapScreen(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.fadeIn,
    ),

    GetPage(
      name: user,
      page: () => const UserScreen(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.leftToRight,
    ),
    GetPage(
      name: backup,
      page: () => const SyncSettingsScreen(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.leftToRight,
    ),
    GetPage(
      name: appearance,
      page: () => const AppearanceScreen(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.leftToRight,
    ),
    GetPage(
      name: notification,
      page: () => const NotificationScreen(),
      transition: Transition.leftToRight,
    ),
    GetPage(
      name: importExport,
      page: () => const ImportExportScreen(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.leftToRight,
    ),
    GetPage(
      name: people,
      page: () => const PeoplePage(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.leftToRight,
    ),
    GetPage(
      name: person,
      page: () => const PersonPage(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.leftToRight,
    ),
    GetPage(
      name: nib,
      page: () => const NibChatPage(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.downToUp,
    ),
    GetPage(
      name: aiSettings,
      page: () => const AiSettingsScreen(),
      middlewares: [AuthMiddleware(requiresAuth: true)],
      transition: Transition.leftToRight,
    ),
    GetPage(
      name: info,
      page: () => const InfoScreen(),
      transition: Transition.leftToRight,
    ),
  ];
}

/// The AuthMiddleware class is a Dart middleware that redirects users based on their authentication
/// status before accessing a route handler function.
class AuthMiddleware extends GetMiddleware {
  final bool requiresAuth;
  AuthMiddleware({this.requiresAuth = false});
  // * The smaller the more important
  @override
  int? get priority => 1;
  String? get id => AccountService.instance.uid;
  // * Function to run before the route's handler function
  @override
  RouteSettings? redirect(String? route) {
    if (id == null && requiresAuth == true) {
      return RouteSettings(name: RouteClass.welcome);
    } else if (id != null && requiresAuth == false) {
      return RouteSettings(name: RouteClass.wrapper);
    }
    return null;
  }
}
