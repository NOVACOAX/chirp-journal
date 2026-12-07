import 'package:chirp_journal/models/journal_model.dart';

/// Whether an entry written at [written] belongs on [day]'s On This Day:
/// same month and day, earlier year. Entries from Feb 29 only show on
/// Feb 29. The notification planner applies the same rule.
bool isOnThisDay(DateTime written, DateTime day) =>
    written.month == day.month &&
    written.day == day.day &&
    written.year < day.year;

/// Visible entries written on [day]'s date in past years, newest first.
/// Entries hidden by the vault (privacy level above 0) are left out, as they
/// are from the notification.
List<JournalModel> onThisDayEntries(
  Iterable<JournalModel> entries,
  DateTime day,
) {
  final matches = [
    for (final entry in entries)
      if (entry.timestamp != null &&
          !entry.isDeleted &&
          entry.privacyLevel == 0 &&
          isOnThisDay(entry.timestamp!, day))
        entry,
  ];
  matches.sort((a, b) => b.timestamp!.compareTo(a.timestamp!));
  return matches;
}

/// The most entries that can be pinned at once.
const int maxPinned = 5;

/// Whether another entry can be pinned. A journal that already has more
/// than [maxPinned] (pinned before the limit existed) keeps them, but can't
/// pin more until it's back under the limit.
bool canPinAnother(Iterable<JournalModel> entries) =>
    entries.where((entry) => entry.pinned && !entry.isDeleted).length <
    maxPinned;

/// How long ago [written] was, for the label on a card: "Today",
/// "Yesterday", "3 days ago", "2 weeks ago", "5 months ago", "1 year ago".
/// Years and months count calendar boundaries, so an entry from this date
/// last year is always "1 year ago".
String writtenAgoLabel(DateTime written, DateTime now) {
  final writtenDay = DateTime(written.year, written.month, written.day);
  final today = DateTime(now.year, now.month, now.day);
  final days = today.difference(writtenDay).inDays;
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < 7) return '$days days ago';
  if (days < 30) {
    final weeks = days ~/ 7;
    return weeks == 1 ? '1 week ago' : '$weeks weeks ago';
  }

  var months =
      (today.year - writtenDay.year) * 12 + today.month - writtenDay.month;
  if (today.day < writtenDay.day) months--;
  if (months < 12) {
    return months <= 1 ? '1 month ago' : '$months months ago';
  }
  final years = months ~/ 12;
  return years == 1 ? '1 year ago' : '$years years ago';
}
