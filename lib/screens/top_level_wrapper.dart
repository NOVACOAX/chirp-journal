import 'package:chirp_journal/screens/onboarding/onboarding_page.dart';
import 'package:chirp_journal/widgets/vault/vault_button.dart';
import 'package:chirp_journal/widgets/profile_image.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/widgets/search_results.dart';
import 'package:chirp_journal/services/routes.dart';
import 'package:chirp_journal/services/streak_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/services/sync/sync_service.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/calendar/calendar.dart';
import 'package:chirp_journal/screens/home/home.dart';
import 'package:chirp_journal/screens/journal/journal.dart';
import 'package:chirp_journal/screens/media/media.dart';
import 'package:chirp_journal/screens/other/entry_list.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/dialog_helper_widget.dart';
import 'package:chirp_journal/widgets/drawers_widget.dart';
import 'package:chirp_journal/services/tea.dart';
import 'package:chirp_journal/widgets/new_entry_sheet.dart';
import 'package:chirp_journal/widgets/two_pane_scaffold.dart';

/// The `TopLevelWrapper` class is a StatefulWidget that manages a PageView with a
/// BottomNavigationBar for navigating between different screens in a Flutter app.
class TopLevelWrapper extends StatefulWidget {
  const TopLevelWrapper({super.key});

  @override
  State<TopLevelWrapper> createState() => _TopLevelWrapperState();
}

class _TopLevelWrapperState extends State<TopLevelWrapper> {
  final PageController pageController = PageController(initialPage: 0);
  final RxList<JournalModel> selectedEntries = <JournalModel>[].obs;
  final SearchController _searchController = SearchController();
  final FocusNode _searchFocusNode = FocusNode();
  final Rx<SearchFilters> _searchFilters = const SearchFilters().obs;
  // bool _showDetail = false;
  int currentIndex = 0;
  bool hideBottomBar = false;
  // * 12 is the padding, 80 is the width of the navigation rail
  final double minWidth = 800 - 80;

  @override
  void initState() {
    super.initState();
    // * The journal is open: streak moments, once the first sync is in.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // * First run on this phone: the cards with Nib, then the streak.
      await Onboarding.maybeShow(entries: allJournalEntries.length);
      await StreakService.instance.checkOnOpen();
    });
  }

  @override
  void dispose() {
    pageController.dispose();
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void updatedSelectedEntries(List<JournalModel> newList) {
    // * Check if the new list is different from the current list
    if (selectedEntries.length != newList.length ||
        !selectedEntries.every((entry) => newList.contains(entry))) {
      selectedEntries.value = newList;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.bottom, SystemUiOverlay.top],
    );
    setState(() {});
    // * Map index to page type and log analytics
    final pageType = {
      0: NewEntryPageType.home,
      1: NewEntryPageType.media,
      2: NewEntryPageType.calendar,
      // 3: NewEntryPageType.map, // Uncomment if MapWidget is used
    }[currentIndex];

    return DefaultTabController(
      length: 3,
      child: Container(
        color: Color.lerp(
          Get.theme.colorScheme.surface,
          Get.theme.colorScheme.surfaceContainerHighest,
          0.3,
        ),
        child: SafeArea(
          top: false,
          child: ClipRect(
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Obx(() {
                  return Scaffold(
                    extendBody: true,
                    drawer: AppDrawers().mainDrawer(_searchController),
                    // ignore: deprecated_member_use
                    body: WillPopScope(
                      onWillPop: () async {
                        if (kDebugMode) {
                          print('pop invoked');
                        }
                        if (selectedEntries.isNotEmpty) {
                          if (kDebugMode) {
                            print('clearing');
                          }
                          selectedEntries.clear();
                          setState(() {});
                          return false;
                        } else if (pageController.page != 0.0) {
                          if (kDebugMode) {
                            print('Jumping');
                          }
                          pageController.jumpToPage(0);
                          setState(() {});
                          return false;
                        } else {
                          if (kDebugMode) {
                            print('popping');
                          }
                          return true;
                        }
                      },
                      child: SafeArea(
                        child: Row(
                          children: [
                            if (constraints.maxWidth > 600)
                              NavRail(
                                currentIndex: currentIndex,
                                pageController: pageController,
                                pageType: pageType,
                              ),
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  right: constraints.maxWidth > 800
                                      ? 12.0
                                      : 0.0,
                                ),
                                child: TwoPaneScaffold(
                                  minWidth: minWidth,
                                  // * Main pane: your PageView with Home, Media, Calendar pages.
                                  mainPane: _buildMainPane(constraints),
                                  // * Detail pane: if an entry is selected, show its details.
                                  detailBuilder:
                                      (
                                        context,
                                        clearDetail,
                                        twoPaneConstraints,
                                      ) {
                                        return Journal(
                                          // * Fresh state per entry: the
                                          // * mood card is per entry.
                                          key: ValueKey(selectedEntryId.value),
                                          entryId: selectedEntryId.value,
                                          // * Matches TwoPaneScaffold, which
                                          // * is single-pane up to minWidth.
                                          isTwoPane:
                                              twoPaneConstraints.maxWidth >
                                              minWidth,
                                          searchController: _searchController,
                                        );
                                      },
                                  defaultDetailBuilder: (context, clearDetail) {
                                    return Center(
                                      child: Text(
                                        "Select an entry",
                                        style: Get.theme.textTheme.labelLarge!
                                            .copyWith(
                                              color:
                                                  Get.theme.colorScheme.outline,
                                            ),
                                      ),
                                    );
                                  },
                                  hideSecondaryPane:
                                      selectedEntryId.value.isEmpty &&
                                      currentIndex == 1 &&
                                      constraints.maxWidth >= 800,
                                  showDetail: selectedEntryId.value.isNotEmpty,
                                  setShowDetail: (bool value) {
                                    selectedEntryId.value = '';
                                  },
                                  // * Phone: on the way out of a new entry, ask
                                  // * about tea, then for a mood.
                                  beforeCloseDetail: () => askOnLeavingNewEntry(
                                    context,
                                    selectedEntryId.value,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    bottomNavigationBar:
                        constraints.maxWidth > 600 ||
                            (constraints.maxWidth <= 600 &&
                                selectedEntryId.value.isNotEmpty)
                        ? null
                        : BottomNavigationBar(
                            currentIndex: currentIndex,
                            type: BottomNavigationBarType.fixed,
                            onTap: (index) {
                              pageController.jumpToPage(index);
                            },
                            items: const [
                              BottomNavigationBarItem(
                                icon: Icon(Icons.calendar_view_day_outlined),
                                activeIcon: Icon(Icons.calendar_view_day),
                                label: 'Home',
                              ),
                              BottomNavigationBarItem(
                                icon: Icon(Icons.perm_media_outlined),
                                activeIcon: Icon(Icons.perm_media),
                                label: 'Media',
                              ),
                              BottomNavigationBarItem(
                                icon: Icon(Icons.calendar_month_outlined),
                                activeIcon: Icon(Icons.calendar_month),
                                label: 'Calendar',
                              ),
                              // BottomNavigationBarItem(
                              //   icon: Icon(Icons.map_outlined),
                              //   activeIcon: Icon(Icons.map),
                              //   label: 'Map',
                              // ),
                            ],
                            backgroundColor: Color.lerp(
                              Get.theme.colorScheme.surface,
                              Get.theme.colorScheme.surfaceContainerHighest,
                              0.3,
                            )!,
                          ),
                    floatingActionButton:
                        constraints.maxWidth > 600 ||
                            (constraints.maxWidth <= 600 &&
                                selectedEntryId.value.isNotEmpty)
                        ? null
                        : JournalCreationFloatingAction(pageType: pageType),
                  );
                });
              },
            ),
          ),
        ),
      ),
    );
  }

  Column _buildMainPane(BoxConstraints constraints) {
    return Column(
      children: [
        selectedEntries.isNotEmpty
            ? AppBar(
                title: Text('${selectedEntries.length} selected'),
                backgroundColor: Get.theme.colorScheme.surfaceContainerHighest,
                elevation: 2,
                leading: IconButton(
                  onPressed: () {
                    selectedEntries.clear();
                    setState(() {});
                  },
                  icon: const Icon(Icons.close),
                ),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () async {
                      bool prompted = false;
                      await Get.dialog(
                        AlertDialog(
                          title: const Text('Confirm Deletion'),
                          content: const Text(
                            'Are you sure you want to delete these entries? This action cannot be undone.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () {
                                Navigator.of(context).pop();
                              },
                              child: const Text('Cancel'),
                            ),
                            TextButton(
                              onPressed: () {
                                prompted = true;
                                Navigator.of(context).pop();
                              },
                              child: const Text('Delete'),
                            ),
                          ],
                        ),
                      );
                      if (prompted) {
                        DialogHelper.showLoading();
                        for (JournalModel selectedEntry in selectedEntries) {
                          await JournalEntriesController.instance.deleteEntry(
                            id: selectedEntry.id ?? '',
                          );
                        }
                        DialogHelper.hideLoading();
                      }
                      selectedEntries.clear();
                      setState(() {});
                    },
                  ),
                ],
              )
            : Padding(
                padding: constraints.maxWidth > 800
                    ? const EdgeInsets.only(bottom: 12.0)
                    : const EdgeInsets.fromLTRB(12.0, 12.0, 12.0, 8.0),
                child: searchAnchorWidget(constraints),
              ),
        Expanded(
          child: ClipRRect(
            borderRadius: constraints.maxWidth > 600
                ? BorderRadius.circular(12)
                : BorderRadius.zero,
            child: Container(
              decoration: BoxDecoration(
                color: constraints.maxWidth > 600
                    ? Get.theme.colorScheme.surfaceContainerHighest.withValues(
                        alpha: 0.5,
                      )
                    : Get.theme.colorScheme.surface,
              ),
              child: RepaintBoundary(
                child: PageView(
                  physics: const NeverScrollableScrollPhysics(),
                  controller: pageController,
                  onPageChanged: (index) {
                    setState(() {
                      currentIndex = index;
                      if (index != 2) {
                        hideBottomBar = false;
                      }
                    });
                  },
                  children: [
                    Home(
                      selectedEntries: selectedEntries,
                      updatedSelectedEntries: updatedSelectedEntries,
                    ),
                    Media(
                      selectedEntries: selectedEntries,
                      updatedSelectedEntries: updatedSelectedEntries,
                      constraints: constraints,
                    ),
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: constraints.maxWidth > 600 ? 6.0 : 0.0,
                      ),
                      child: const Calendar(),
                    ),
                    // const MapWidget(),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  SearchAnchor searchAnchorWidget(BoxConstraints constraints) {
    return SearchAnchor(
      isFullScreen: constraints.maxWidth < 600,
      viewHintText: 'Search entries',
      searchController: _searchController,
      viewLeading: IconButton(
        onPressed: () {
          _searchController.closeView(null);
          _searchFocusNode.unfocus();
          _searchController.clear();
        },
        icon: const Icon(Icons.arrow_back),
      ),
      builder: (BuildContext context, SearchController controller) {
        return SearchBar(
          controller: controller,
          autoFocus: false,
          focusNode: _searchFocusNode,
          hintText: 'Search entries',
          onTapOutside: (_) {
            _searchFocusNode.unfocus();
            _searchController.clear();
          },
          onTap: () {
            controller.openView();
          },
          onChanged: (String value) {
            controller.openView();
          },
          leading: constraints.maxWidth > 600
              ? Tooltip(
                  message: 'Search entries',
                  child: IconButton(
                    onPressed: () {
                      controller.openView();
                    },
                    icon: const Icon(Icons.search),
                  ),
                )
              : IconButton(
                  onPressed: () {
                    Scaffold.of(context).openDrawer();
                  },
                  icon: const Icon(Icons.menu),
                ),
          trailing: <Widget>[
            Row(
              children: [
                if (constraints.maxWidth <= 600)
                  Tooltip(
                    message: 'Search entries',
                    child: IconButton(
                      onPressed: () {
                        controller.openView();
                      },
                      icon: const Icon(Icons.search),
                    ),
                  ),
                const VaultButton(),
                const SizedBox(width: 4),
                Tooltip(
                  message: 'Account',
                  child: Obx(() {
                    return InkWell(
                      borderRadius: BorderRadius.circular(100),
                      onTap: () {
                        Get.toNamed(
                          RouteClass.settings,
                          arguments: {'selectedPage': 'account'},
                        );
                      },
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          // * Progress ring while sync runs.
                          if (SyncService.instance.syncing.value)
                            SizedBox(
                              width: 40,
                              height: 40,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  Get.theme.colorScheme.primary,
                                ),
                              ),
                            ),
                          // * CircleAvatar with reduced radius
                          CircleAvatar(
                            radius: SyncService.instance.syncing.value
                                ? 19
                                : 20,
                            foregroundImage:
                                userData.value.displayPicture != null
                                ? profileImageProvider(
                                    userData.value.displayPicture,
                                  )!
                                : const AssetImage(
                                        '.assets/images/erik-jan-leusink---SDX4KWIbA-unsplash.webp',
                                      )
                                      as ImageProvider<Object>,
                          ),
                          if (SyncService.instance.syncing.value)
                            Positioned(
                              bottom: -2,
                              right: 0,
                              child: Icon(
                                Icons.sync,
                                size: 18,
                                color: Get.theme.colorScheme.primaryContainer,
                              ),
                            ),
                        ],
                      ),
                    );
                  }),
                ),
              ],
            ),
          ],
        );
      },
      suggestionsBuilder: (BuildContext context, SearchController controller) {
        List<JournalModel> searchedEntries = [];
        List<Map<String, dynamic>> filteredResults = [];
        SearchType? searchType;

        switch (controller.text) {
          case 'favorites':
            searchType = SearchType.favorite;
            break;
          case 'places':
            searchType = SearchType.place;
            break;
          case 'tags':
            searchType = SearchType.label;
            break;
          default:
            searchType = null;
        }

        void selectResult(Map<String, dynamic> result) {
          searchedEntries = journalEntriesList
              .where((entry) => result['entryId'].contains(entry.id))
              .toList();
          WidgetsBinding.instance.addPostFrameCallback((_) {
            setState(() {});
          });
        }

        if (controller.text == 'favorites' ||
            controller.text == 'tags' ||
            controller.text == 'places') {
          filteredResults = compiledJournalEntriesList
              .where((entry) => entry['type'] == searchType)
              .toList();
          Analytics.logFilter(
            filterTerm: controller.text,
            resultCount: filteredResults.length,
          );
          // if (controller.text == 'favorites') {
          // print(filteredResults);
          // selectResult(filteredResults.first);
          // }
        } else if (controller.text.startsWith('favorites >') ||
            controller.text.startsWith('tags >') ||
            controller.text.startsWith('places >')) {
          var filter = controller.text.contains(' > ')
              ? controller.text.split(' > ').first
              : controller.text;
          var title = controller.text.contains(' > ')
              ? controller.text.split(' > ').skip(1).join(' > ')
              : controller.text;
          if (title != controller.text && filter != controller.text) {
            switch (filter) {
              case 'favorites':
                searchType = SearchType.favorite;
                break;
              case 'places':
                searchType = SearchType.place;
                break;
              case 'tags':
                searchType = SearchType.label;
                break;
              default:
                searchType = null;
            }
            filteredResults = compiledJournalEntriesList
                .where((entry) => entry['type'] == searchType)
                .toList();
            var result = filteredResults.firstWhereOrNull(
              (filter) => filter['title'] == title,
            );
            if (result != null) {
              selectResult(result);
            } else {
              Analytics.logError(
                errorMessage:
                    "No search result found. Result were expected. searchType: $searchType",
                errorCode: '199',
              );
            }
          }
        } else {
          filteredResults = compiledJournalEntriesList
              .where(
                (entry) =>
                    entry['title'].toString().toLowerCase().contains(
                      controller.text.toLowerCase(),
                    ) &&
                    (searchType == null || entry['type'] == searchType),
              )
              .toList();
          // * What the writer searches for stays on the phone: no analytics.
        }

        void openEntry(String id) {
          controller.closeView(controller.text);
          selectedEntryId.value = id;
        }

        final bool browsing =
            controller.text == 'favorites' ||
            controller.text == 'tags' ||
            controller.text == 'places' ||
            controller.text.startsWith('favorites >') ||
            controller.text.startsWith('tags >') ||
            controller.text.startsWith('places >');

        if (!browsing && controller.text.trim().isNotEmpty) {
          // * Full-text search, with matching tags and places on top.
          return [
            for (final filter
                in filteredResults
                    .where((f) => f['type'] != SearchType.favorite)
                    .take(5))
              ListTile(
                title: Text(filter['title']),
                leading: Icon(
                  filter['type'] == SearchType.favorite
                      ? Icons.favorite
                      : filter['type'] == SearchType.label
                      ? Icons.tag
                      : Icons.place,
                ),
                trailing: Text('${filter['entryId'].length}'),
                onTap: () {
                  controller.text =
                      "${filter['type'] == SearchType.label ? 'tags' : 'places'}"
                      " > ${filter['title']}";
                },
              ),
            SearchResultsView(
              query: controller.text,
              filters: _searchFilters,
              onOpen: openEntry,
            ),
          ];
        }

        if (controller.text.isEmpty || controller.text == '') {
          return [
            // * Filters alone (e.g. "videos in March") also find entries.
            SearchResultsView(
              query: '',
              filters: _searchFilters,
              onOpen: openEntry,
            ),
            ListTile(
              title: const Text('Favorites'),
              leading: const Icon(Icons.favorite),
              onTap: () {
                controller.text = 'favorites > favorite';
              },
            ),
            ListTile(
              title: const Text('Tags'),
              leading: const Icon(Icons.tag),
              onTap: () {
                controller.text = 'tags';
              },
            ),
            ListTile(
              title: const Text('Places'),
              leading: const Icon(Icons.place),
              onTap: () {
                controller.text = 'places';
              },
            ),
          ];
        } else {
          if (filteredResults.isNotEmpty && searchedEntries.isEmpty) {
            return filteredResults.map((filter) {
              return ListTile(
                title: Text(filter['title']),
                leading: Icon(
                  filter['type'] == SearchType.favorite
                      ? Icons.favorite
                      : filter['type'] == SearchType.label
                      ? Icons.tag
                      : Icons.place,
                ),
                trailing: Text('${filter['entryId'].length}'),
                onTap: () {
                  controller.text = "${controller.text} > ${filter['title']}";
                },
              );
            });
          } else if (searchedEntries.isNotEmpty) {
            return [
              for (JournalModel entry in searchedEntries)
                InkWell(
                  onTap: () {
                    controller.closeView(controller.text);
                    selectedEntryId.value = entry.id!;
                  },
                  child: EntryListWidget(entry: entry, isSmall: true),
                ),
            ];
          } else {
            return [const ListTile(title: Text('No results found'))];
          }
        }
      },
    );
  }
}

class NavRail extends StatelessWidget {
  const NavRail({
    super.key,
    required this.currentIndex,
    required this.pageController,
    required this.pageType,
  });

  final int currentIndex;
  final PageController pageController;
  final NewEntryPageType? pageType;

  @override
  Widget build(BuildContext context) {
    return NavigationRail(
      selectedIndex: currentIndex,
      groupAlignment: -0.9,
      onDestinationSelected: (int index) {
        pageController.jumpToPage(index);
      },
      labelType: NavigationRailLabelType.all,
      leading: Column(
        children: [
          const SizedBox(height: 10),
          Builder(
            builder: (context) {
              return IconButton(
                onPressed: () {
                  Scaffold.of(context).openDrawer();
                },
                icon: const Icon(Icons.menu),
              );
            },
          ),
          const SizedBox(height: 10),
          JournalCreationFloatingAction(pageType: pageType),
        ],
      ),
      destinations: const <NavigationRailDestination>[
        NavigationRailDestination(
          icon: Icon(Icons.calendar_view_day_outlined),
          selectedIcon: Icon(Icons.calendar_view_day),
          label: Text('Home'),
        ),
        NavigationRailDestination(
          icon: Icon(Icons.perm_media_outlined),
          selectedIcon: Icon(Icons.perm_media),
          label: Text('Media'),
        ),
        NavigationRailDestination(
          icon: Icon(Icons.calendar_month_outlined),
          selectedIcon: Icon(Icons.calendar_month),
          label: Text('Calendar'),
        ),
      ],
    );
  }
}

class JournalCreationFloatingAction extends StatelessWidget {
  const JournalCreationFloatingAction({super.key, required this.pageType});

  final NewEntryPageType? pageType;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: 'Create a new entry',
      child: FloatingActionButton(
        onPressed: () async {
          final kind = await showNewEntrySheet(context);
          if (kind != null) await startEntry(kind, page: pageType);
        },
        backgroundColor: Get.theme.colorScheme.tertiaryContainer,
        child: Icon(
          Icons.edit_outlined,
          color: Get.theme.colorScheme.onTertiaryContainer,
        ),
      ),
    );
  }
}
