import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/other/entry_list.dart';
import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/functions.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:scrollable_clean_calendar/controllers/clean_calendar_controller.dart';
import 'package:scrollable_clean_calendar/scrollable_clean_calendar.dart';
import 'package:scrollable_clean_calendar/utils/enums.dart';

class Calendar extends StatefulWidget {
  const Calendar({super.key});

  @override
  State<Calendar> createState() => _CalendarState();
}

class _CalendarState extends State<Calendar> {
  late DateTime? tappedDay;
  late Worker _journalEntriesListener;
  final calendarController = CleanCalendarController(
    minDate:
        (journalEntriesList.isNotEmpty &&
            journalEntriesList.last.timestamp != null)
        ? journalEntriesList.last.timestamp!.add(const Duration(days: -50))
        : DateTime(2023, 8, 12),
    maxDate: DateTime.now().add(const Duration(days: 365)),
    rangeMode: false,
    weekdayStart: DateTime.monday,
    initialFocusDate: DateTime.now(),
    initialDateSelected: DateTime.now(),
    onDayTapped: (date) {
      if (kDebugMode) {
        print('Date: ${date.toString()} Was tapped');
      }
      List<JournalModel> dateEntries = AppFunctions().getEntriesByDate(date);
      Get.dialog(
        transitionDuration: const Duration(milliseconds: 100),
        AlertDialog(
          title: Text(
            '${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(date), TimeFormatType.date)} '
            '${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(date), TimeFormatType.month)} '
            '${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(date), TimeFormatType.year)}, '
            '${AppFunctions().formatFirebaseTimestamp(Timestamp.fromDate(date), TimeFormatType.day)}',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: () async {
                  var newEntry = JournalModel(
                    id: DateTime.now().microsecondsSinceEpoch.toString(),
                    timestamp: DateTime(
                      date.year,
                      date.month,
                      date.day,
                      DateTime.now().hour,
                      DateTime.now().minute,
                    ),
                  );
                  await JournalEntriesController.instance
                      .saveEntriesToLocalStorage(newEntry);
                  Navigator.of(Get.overlayContext!).pop();
                  Analytics.logEntryCreate(
                    page: NewEntryPageType.calendar,
                    buttonClicked: NewEntryButtonType.calendarDateButton,
                  );
                  selectedEntryId.value = newEntry.id!;
                },
                child: ListTile(
                  mouseCursor: MouseCursor.defer,
                  iconColor: Get.theme.colorScheme.onTertiaryContainer,
                  tileColor: Get.theme.colorScheme.tertiaryContainer,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12.0),
                  ),
                  title: Text(
                    'New entry',
                    style: Get.theme.textTheme.titleMedium?.copyWith(
                      color: Get.theme.colorScheme.onTertiaryContainer,
                    ),
                  ),
                  leading: const Icon(Icons.edit_outlined),
                ),
              ),
              if (dateEntries.isNotEmpty)
                SizedBox(
                  height: dateEntries.length <= 5
                      ? dateEntries.length * 90
                      : 440,
                  child: SingleChildScrollView(
                    physics: const BouncingScrollPhysics(),
                    child: Column(
                      children: dateEntries.map((entry) {
                        return InkWell(
                          onTap: () {
                            Navigator.of(Get.overlayContext!).pop();
                            selectedEntryId.value = entry.id!;
                          },
                          child: EntryListWidget(entry: entry, isSmall: true),
                        );
                      }).toList(),
                    ),
                  ),
                )
              else
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12.0),
                    child: Text(
                      'No entries for this date.',
                      style: Get.theme.textTheme.labelLarge,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

  final _entryMap = <String, JournalModel>{}.obs;
  final RxBool _isLoading = true.obs;

  @override
  void initState() {
    super.initState();
    _journalEntriesListener = ever(journalEntriesList, (_) {
      _generateEntryMap();
    });
    _loadData();
  }

  Future<void> _loadData() async {
    try {
      // * Simulate loading data
      _generateEntryMap();
      await Future.delayed(const Duration(seconds: 2));
    } catch (e) {
      if (kDebugMode) {
        print('Error loading data: $e');
      }
    } finally {
      _isLoading.value = false;
    }
  }

  void _generateEntryMap() {
    _entryMap.clear();
    for (var entry in journalEntriesList) {
      DateTime entryDate = entry.timestamp!;
      String dateKey = '${entryDate.year}-${entryDate.month}-${entryDate.day}';
      _entryMap[dateKey] = entry;
    }
  }

  @override
  void dispose() {
    _journalEntriesListener.dispose();
    calendarController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.bottom, SystemUiOverlay.top],
    );
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Obx(() {
          if (_isLoading.value) {
            return const Center(child: CircularProgressIndicator());
          } else {
            return ScrollableCleanCalendar(
              calendarController: calendarController,
              layout: Layout.BEAUTY,
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 12),
              calendarCrossAxisSpacing: 3,
              calendarMainAxisSpacing: 3,
              spaceBetweenCalendars: 30,
              spaceBetweenMonthAndCalendar: 15,
              monthTextAlign: TextAlign.start,
              monthTextStyle: Get.theme.textTheme.headlineSmall!.copyWith(
                color: Get.theme.colorScheme.onSurface,
              ),
              weekdayTextStyle: Get.theme.textTheme.labelMedium!.copyWith(
                color: Get.theme.colorScheme.onSurfaceVariant,
              ),
              daySelectedBackgroundColor: Get.theme.colorScheme.outline,
              dayBuilder: (context, day) {
                String dateKey =
                    '${day.day.year}-${day.day.month}-${day.day.day}';
                JournalModel? dayEntry = _entryMap[dateKey];
                bool hasMatchingEntry = dayEntry != null;
                Uri? uri;
                bool isUrl = false;
                var mediaPath = Rx<String?>(null);
                if (dayEntry?.images?.isNotEmpty ?? false) {
                  mediaPath.value = AppFunctions().getFilePath(
                    type: Filetype.image,
                    name: dayEntry?.images?.first ?? '',
                  );
                  uri = Uri.tryParse(mediaPath.value ?? '');
                }
                isUrl = uri != null && uri.hasScheme && uri.host.isNotEmpty;

                return ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    color: hasMatchingEntry
                        ? Get.theme.colorScheme.tertiaryContainer
                        : Colors.transparent,
                    child: Stack(
                      children: [
                        if (dayEntry?.images?.isNotEmpty ?? false)
                          Positioned.fill(
                            child: isUrl
                                ? CachedNetworkImage(
                                    imageUrl: mediaPath.value ?? '',
                                    placeholder: (context, url) =>
                                        const CircularProgressIndicator(),
                                    errorWidget: (context, url, error) =>
                                        Center(
                                          child: Icon(
                                            Icons.error,
                                            color: Get
                                                .theme
                                                .colorScheme
                                                .onTertiaryContainer,
                                            size: 10,
                                          ),
                                        ),
                                    fit: BoxFit.cover,
                                    memCacheHeight: 150,
                                    memCacheWidth: 150,
                                  )
                                : FutureBuilder<File>(
                                    future: AppFunctions().resizeImage(
                                      File(mediaPath.value ?? ''),
                                      150,
                                    ),
                                    builder: (context, snapshot) {
                                      if (snapshot.connectionState ==
                                              ConnectionState.done &&
                                          snapshot.hasData) {
                                        return Image.file(
                                          snapshot.data!,
                                          fit: BoxFit.cover,
                                        );
                                      }
                                      return const SizedBox(
                                        width: 10,
                                        height: 10,
                                        child: Center(
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                          )
                        // Center(
                        //   child: Icon(Icons.photo,
                        //       size: 30,
                        //       color:
                        //           Get.theme.colorScheme.onTertiaryContainer),
                        // )
                        else if (dayEntry?.videos?.isNotEmpty ?? false)
                          Center(
                            child: Icon(
                              Icons.movie,
                              size: 30,
                              color: Get.theme.colorScheme.onTertiaryContainer,
                            ),
                          )
                        else if (dayEntry?.audio?.isNotEmpty ?? false)
                          Center(
                            child: Icon(
                              Icons.multitrack_audio,
                              size: 30,
                              color: Get.theme.colorScheme.onTertiaryContainer,
                            ),
                          ),
                        Positioned(
                          top: 2,
                          right: 6,
                          child: Text(
                            day.text,
                            style: Get.theme.textTheme.labelLarge!.copyWith(
                              color:
                                  hasMatchingEntry &&
                                      (dayEntry.images?.isNotEmpty ?? false)
                                  ? const Color.fromARGB(255, 242, 242, 242)
                                  : hasMatchingEntry
                                  ? Get.theme.colorScheme.onTertiaryContainer
                                  : Get.theme.colorScheme.onSurface,
                              shadows: [
                                Shadow(
                                  offset: const Offset(2.0, 2.0),
                                  blurRadius: 4.0,
                                  color:
                                      hasMatchingEntry &&
                                          dayEntry.images!.isNotEmpty
                                      ? Colors.black.withValues(alpha: 0.5)
                                      : Colors.black.withValues(alpha: 0.4),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          }
        }),
      ),
    );
  }
}
