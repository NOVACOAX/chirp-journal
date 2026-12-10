/// The "Add update" headings in tea entries: writing them and reading them
/// back. Pure Dart, so the streak rule can read them too.
library;

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _updatePrefix = 'Update · ';

String _two(int n) => n.toString().padLeft(2, '0');

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// "Update · 12 Dec 2026", or "Update · 12 Dec 2026, 14:05" when
/// [lastUpdate] was the same day, so two updates that day can be told apart.
String teaUpdateHeading(DateTime now, {DateTime? lastUpdate}) {
  final date = '${now.day} ${_months[now.month - 1]} ${now.year}';
  final withTime = lastUpdate != null && _sameDay(lastUpdate, now);
  return withTime
      ? '$_updatePrefix$date, ${_two(now.hour)}:${_two(now.minute)}'
      : '$_updatePrefix$date';
}

final _headingPattern = RegExp(
  r'^Update · (\d{1,2}) ([A-Z][a-z]{2}) (\d{4})(?:, (\d{2}):(\d{2}))?$',
);

/// When the update heading [line] was written: that day at midnight when it
/// has no time. Null when [line] isn't one.
DateTime? parseTeaUpdateHeading(String line) {
  final match = _headingPattern.firstMatch(line);
  if (match == null) return null;
  final month = _months.indexOf(match.group(2)!) + 1;
  if (month == 0) return null;
  return DateTime(
    int.parse(match.group(3)!),
    month,
    int.parse(match.group(1)!),
    int.parse(match.group(4) ?? '0'),
    int.parse(match.group(5) ?? '0'),
  );
}
