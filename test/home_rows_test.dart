import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/home_rows.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final today = DateTime(2026, 12, 7, 10);

  group('onThisDayEntries', () {
    test('same date in past years only, newest first', () {
      final entries = [
        JournalModel(id: 'old', timestamp: DateTime(2022, 12, 7, 9)),
        JournalModel(id: 'new', timestamp: DateTime(2025, 12, 7, 20)),
        JournalModel(id: 'thisYear', timestamp: DateTime(2026, 12, 7, 8)),
        JournalModel(id: 'otherDay', timestamp: DateTime(2025, 12, 8)),
        JournalModel(id: 'noDate'),
      ];
      expect(onThisDayEntries(entries, today).map((e) => e.id), ['new', 'old']);
    });

    test('leaves out deleted and vault-hidden entries', () {
      final entries = [
        JournalModel(id: 'gone', timestamp: DateTime(2025, 12, 7))
          ..deletedAt = DateTime(2026),
        JournalModel(
          id: 'hidden',
          timestamp: DateTime(2024, 12, 7),
          privacyLevel: 2,
        ),
      ];
      expect(onThisDayEntries(entries, today), isEmpty);
    });

    test('Feb 29 entries only show on Feb 29', () {
      final leap = [JournalModel(id: 'leap', timestamp: DateTime(2024, 2, 29))];
      expect(onThisDayEntries(leap, DateTime(2027, 2, 28)), isEmpty);
      expect(onThisDayEntries(leap, DateTime(2027, 3, 1)), isEmpty);
      expect(onThisDayEntries(leap, DateTime(2028, 2, 29)), hasLength(1));
    });
  });

  group('canPinAnother', () {
    List<JournalModel> pinned(int n) => [
      for (var i = 0; i < n; i++) JournalModel(id: '$i', pinned: true),
    ];

    test('allows up to $maxPinned', () {
      expect(canPinAnother(pinned(maxPinned - 1)), isTrue);
      expect(canPinAnother(pinned(maxPinned)), isFalse);
    });

    test('a journal over the limit cannot pin more', () {
      expect(canPinAnother(pinned(maxPinned + 2)), isFalse);
    });

    test('deleted entries do not count', () {
      final entries = pinned(maxPinned);
      entries.first.deletedAt = DateTime(2026);
      expect(canPinAnother(entries), isTrue);
    });
  });

  group('writtenAgoLabel', () {
    String label(DateTime written) => writtenAgoLabel(written, today);

    test('days and weeks', () {
      expect(label(DateTime(2026, 12, 7, 23)), 'Today');
      expect(label(DateTime(2026, 12, 6, 23)), 'Yesterday');
      expect(label(DateTime(2026, 12, 4)), '3 days ago');
      expect(label(DateTime(2026, 11, 30)), '1 week ago');
      expect(label(DateTime(2026, 11, 16)), '3 weeks ago');
    });

    test('months count calendar boundaries', () {
      expect(label(DateTime(2026, 11, 7)), '1 month ago');
      expect(label(DateTime(2026, 7, 8)), '4 months ago');
      expect(label(DateTime(2026, 7, 7)), '5 months ago');
    });

    test('the same date last year is exactly 1 year ago', () {
      expect(label(DateTime(2025, 12, 7, 23)), '1 year ago');
      expect(label(DateTime(2025, 12, 8)), '11 months ago');
      expect(label(DateTime(2022, 12, 7)), '4 years ago');
    });
  });
}
