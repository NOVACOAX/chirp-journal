import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/services/ai/ai_settings.dart';
import 'package:chirp_journal/screens/nib/nib_chat_page.dart';
import 'package:chirp_journal/screens/other/feedback.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/services/streak_service.dart';

/// The `AppDrawers` class defines a main drawer widget with various list items for navigation
/// in a Flutter application using the GetX package.
class AppDrawers {
  Drawer mainDrawer(SearchController searchController) {
    return Drawer(
      child: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 16.0),
            child: ListTile(
              title: Text(
                'Chirp Journal',
                style: Get.theme.textTheme.titleLarge,
              ),
            ),
          ),
          Obx(() {
            final streak = StreakService.instance.state.value.current;
            return ListTile(
              leading: const Icon(Icons.local_fire_department_outlined),
              title: Text('Streaks', style: Get.theme.textTheme.titleMedium),
              trailing: Text(
                streak == 1 ? '1 day' : '$streak days',
                style: Get.theme.textTheme.titleMedium,
              ),
              onTap: () {
                Navigator.of(Get.overlayContext!).pop();
                // * The day may have ended since the streak was last worked
                // * out.
                StreakService.instance.recompute();
                Get.toNamed(RouteClass.streaks);
              },
            );
          }),
          ListTile(
            leading: const Icon(Icons.chat_bubble_outline),
            title: Text('Talk to Nib', style: Get.theme.textTheme.titleMedium),
            onTap: () {
              final context = Get.overlayContext!;
              Navigator.of(context).pop();
              openNibChat(Get.context!);
            },
          ),
          // * The drawer is built once with Home; a Builder looks again each
          // * time it opens, so the row follows the AI settings.
          Builder(
            builder: (_) => AiSettings.enabled && AiSettings.personas
                ? ListTile(
                    leading: const Icon(Icons.people_outline),
                    title: Text(
                      'People',
                      style: Get.theme.textTheme.titleMedium,
                    ),
                    onTap: () {
                      Navigator.of(Get.overlayContext!).pop();
                      Get.toNamed(RouteClass.people);
                    },
                  )
                : const SizedBox.shrink(),
          ),
          ListTile(
            leading: const Icon(Icons.insights),
            title: Text('Moods', style: Get.theme.textTheme.titleMedium),
            onTap: () {
              Navigator.of(Get.overlayContext!).pop();
              Get.toNamed(RouteClass.moods);
            },
          ),
          ListTile(
            leading: const Icon(Icons.lightbulb_outline),
            title: Text('Prompts', style: Get.theme.textTheme.titleMedium),
            onTap: () {
              Navigator.of(Get.overlayContext!).pop();
              Get.toNamed(RouteClass.prompts);
            },
          ),
          ListTile(
            leading: const Icon(Icons.movie_outlined),
            title: Text(
              'One second a day',
              style: Get.theme.textTheme.titleMedium,
            ),
            onTap: () {
              Navigator.of(Get.overlayContext!).pop();
              Get.toNamed(RouteClass.clips);
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.favorite_outline),
            title: Text('Favorites', style: Get.theme.textTheme.titleMedium),
            onTap: () {
              Navigator.of(Get.overlayContext!).pop();
              searchController.text = 'favorites > favorite';
              searchController.openView();
            },
          ),
          ListTile(
            leading: const Icon(Icons.tag),
            title: Text('Labels', style: Get.theme.textTheme.titleMedium),
            onTap: () {
              Navigator.of(Get.overlayContext!).pop();
              searchController.text = 'tags';
              searchController.openView();
            },
          ),
          ListTile(
            leading: const Icon(Icons.place_outlined),
            title: Text('Places', style: Get.theme.textTheme.titleMedium),
            onTap: () {
              Navigator.of(Get.overlayContext!).pop();
              searchController.text = 'places';
              searchController.openView();
            },
          ),
          ListTile(
            leading: const Icon(Icons.map_outlined),
            title: Text('Map', style: Get.theme.textTheme.titleMedium),
            onTap: () {
              Navigator.of(Get.overlayContext!).pop();
              Get.toNamed(RouteClass.map);
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.info_outline),
            title: Text('Info', style: Get.theme.textTheme.titleMedium),
            onTap: () {
              Get.toNamed(
                RouteClass.settings,
                arguments: {'selectedPage': 'info'},
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.feedback_outlined),
            title: Text('Feedback', style: Get.theme.textTheme.titleMedium),
            onTap: () {
              Navigator.of(Get.overlayContext!).pop();
              showFeedbackOverlay();
            },
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: Text('Settings', style: Get.theme.textTheme.titleMedium),
            onTap: () {
              Get.offAndToNamed(RouteClass.settings);
            },
          ),
        ],
      ),
    );
  }
}
