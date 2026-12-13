import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/badges.dart';
import 'package:chirp_journal/services/streaks.dart';
import 'package:chirp_journal/widgets/badges/badge_art.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int day, [int month = 12]) => DateTime(2026, month, day);

JournalModel entry(
  DateTime ts, {
  int? mood,
  String? promptId,
  List<String> images = const [],
  bool deleted = false,
  int privacy = 0,
}) {
  final e = JournalModel(
    id: ts.microsecondsSinceEpoch.toString(),
    timestamp: ts,
    mood: mood,
    promptId: promptId,
    images: images,
    privacyLevel: privacy,
  );
  if (deleted) e.deletedAt = ts;
  return e;
}

StreakState streak({int longest = 0, Map<DateTime, StreakDay>? days}) =>
    StreakState(
      current: 0,
      longest: longest,
      freezes: 0,
      writtenToday: false,
      currentStart: null,
      days: days ?? const {},
      repairable: null,
    );

void main() {
  group('thresholds and ids', () {
    test('thresholds match the design', () {
      expect(badgeThresholds[BadgeKind.streak], [7, 30, 100]);
      expect(badgeThresholds[BadgeKind.entries], [10, 100, 500]);
      expect(badgeThresholds[BadgeKind.moods], [7, 30, 100]);
      expect(badgeThresholds[BadgeKind.photos], [10, 100, 500]);
      expect(badgeThresholds[BadgeKind.prompts], [5, 25, 100]);
      expect(badgeThresholds[BadgeKind.weekends], [4, 12, 52]);
    });

    test('badgeId uses tier index plus one', () {
      expect(badgeId(BadgeKind.entries, BadgeTier.bronze), 'entries-1');
      expect(badgeId(BadgeKind.weekends, BadgeTier.gold), 'weekends-3');
    });

    test('parseBadgeId round trips and rejects junk', () {
      final p = parseBadgeId('photos-3')!;
      expect(p.kind, BadgeKind.photos);
      expect(p.tier, BadgeTier.gold);
      for (final k in BadgeKind.values) {
        for (final t in BadgeTier.values) {
          final r = parseBadgeId(badgeId(k, t))!;
          expect((r.kind, r.tier), (k, t));
        }
      }
      for (final junk in ['', 'photos', 'photos-0', 'photos-4', 'x-1', '-1']) {
        expect(parseBadgeId(junk), isNull, reason: junk);
      }
    });
  });

  group('reachedBadges', () {
    test('every tier at or under the count', () {
      final r = reachedBadges({BadgeKind.entries: 100});
      expect(r, containsAll(['entries-1', 'entries-2']));
      expect(r, isNot(contains('entries-3')));
    });

    test('missing and low counts earn nothing', () {
      expect(reachedBadges({BadgeKind.entries: 9}), isEmpty);
      expect(reachedBadges({}), isEmpty);
    });

    test('exact threshold counts', () {
      expect(reachedBadges({BadgeKind.streak: 7}), {'streak-1'});
    });
  });

  group('badgeCounts', () {
    test('streak is the longest', () {
      expect(badgeCounts([], streak(longest: 12))[BadgeKind.streak], 12);
    });

    test('every kind is present, zero when empty', () {
      final c = badgeCounts([], streak());
      expect(c.keys.toSet(), BadgeKind.values.toSet());
      expect(c.values.every((v) => v == 0), isTrue);
    });

    test('entries count what is visible: opened vault entries, never '
        'waiting or sealed ones', () {
      final c = badgeCounts([
        entry(d(1)),
        entry(d(2), privacy: 1),
        entry(d(3), deleted: true),
        entry(d(4), privacy: 2),
        entry(d(5), privacy: 2)..sealed = 'v1:abc',
      ], streak());
      expect(c[BadgeKind.entries], 2);
    });

    test('clips do not count as entries or photos', () {
      final c = badgeCounts([
        entry(d(1)),
        JournalModel(
          id: 'clip1',
          timestamp: d(2),
          videos: ['clip_x.mp4'],
          kind: 'clip',
        ),
      ], streak());
      expect(c[BadgeKind.entries], 1);
      expect(c[BadgeKind.photos], 0);
    });

    test('mood days dedupe and skip entries without a mood', () {
      final c = badgeCounts([
        entry(DateTime(2026, 12, 1, 8), mood: 3),
        entry(DateTime(2026, 12, 1, 20), mood: 4),
        entry(d(2), mood: 2),
        entry(d(3)),
        entry(d(4), mood: 5, deleted: true),
      ], streak());
      expect(c[BadgeKind.moods], 2);
    });

    test('photos sum images of live entries', () {
      final c = badgeCounts([
        entry(d(1), images: ['a', 'b']),
        entry(d(2), images: ['c']),
        entry(d(3), images: ['d', 'e', 'f'], deleted: true),
        entry(d(4)),
      ], streak());
      expect(c[BadgeKind.photos], 3);
    });

    test('prompts count live entries with a prompt', () {
      final c = badgeCounts([
        entry(d(1), promptId: 'p1'),
        entry(d(2), promptId: 'p2'),
        entry(d(3)),
        entry(d(4), promptId: 'p3', deleted: true),
      ], streak());
      expect(c[BadgeKind.prompts], 2);
    });

    test('Saturday and Sunday together are one weekend', () {
      // 2026-12-05 is a Saturday.
      expect(d(5).weekday, DateTime.saturday);
      final c = badgeCounts(
        [],
        streak(
          days: {
            d(5): StreakDay.written,
            d(6): StreakDay.written,
            d(12): StreakDay.written, // Saturday
            d(14): StreakDay.written, // Monday, not a weekend
          },
        ),
      );
      expect(c[BadgeKind.weekends], 2);
    });

    test('a lone Sunday is a weekend; frozen and missed do not count', () {
      final c = badgeCounts(
        [],
        streak(
          days: {
            d(6): StreakDay.written, // Sunday
            d(12): StreakDay.frozen, // Saturday
            d(13): StreakDay.missed, // Sunday
            d(19): StreakDay.missed, // Saturday
          },
        ),
      );
      expect(c[BadgeKind.weekends], 1);
    });

    test('Sunday at a month boundary pairs with the Saturday before', () {
      // 2027-05-01 is a Saturday, 2027-05-02 a Sunday; 2027-07-31 a Saturday and 2027-08-01 a Sunday.
      final c = badgeCounts(
        [],
        streak(
          days: {
            DateTime(2027, 5, 1): StreakDay.written,
            DateTime(2027, 5, 2): StreakDay.written,
            DateTime(2027, 8, 1): StreakDay.written,
            DateTime(2027, 7, 31): StreakDay.written,
          },
        ),
      );
      expect(c[BadgeKind.weekends], 2);
    });
  });

  group('topTier', () {
    test('highest earned tier of the kind', () {
      final earned = {'entries-1': 5, 'entries-2': 9, 'photos-1': 3};
      expect(topTier(BadgeKind.entries, earned), BadgeTier.silver);
      expect(topTier(BadgeKind.photos, earned), BadgeTier.bronze);
      expect(topTier(BadgeKind.streak, earned), isNull);
    });
  });

  group('mergeEarned', () {
    test('union, earliest time wins', () {
      expect(mergeEarned({'a': 5}, {'a': 3, 'b': 9}), {'a': 3, 'b': 9});
      expect(mergeEarned({'a': 3}, {'a': 5}), {'a': 3});
      expect(mergeEarned({}, {}), isEmpty);
    });

    test('does not change its inputs', () {
      final a = {'a': 5};
      mergeEarned(a, {'a': 3});
      expect(a, {'a': 5});
    });
  });

  group('words', () {
    test('every kind and tier has a title and description', () {
      for (final k in BadgeKind.values) {
        expect(badgeTitle(k), isNotEmpty);
        for (final t in BadgeTier.values) {
          expect(badgeDescription(k, t), isNotEmpty);
        }
      }
    });

    test('descriptions mention the threshold', () {
      final n = badgeThresholds[BadgeKind.entries]![1];
      expect(
        badgeDescription(BadgeKind.entries, BadgeTier.silver),
        contains('$n'),
      );
    });
  });

  group('BadgeArt', () {
    testWidgets('pumps for every kind and tier, and unearned', (tester) async {
      for (final k in BadgeKind.values) {
        for (final t in [...BadgeTier.values, null]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Center(
                child: BadgeArt(kind: k, tier: t, size: 64),
              ),
            ),
          );
          expect(find.byType(BadgeArt), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets('accepts animate and phase', (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: BadgeArt(
            kind: BadgeKind.streak,
            tier: BadgeTier.gold,
            animate: false,
            phase: Duration(milliseconds: 500),
          ),
        ),
      );
      expect(find.byType(BadgeArt), findsOneWidget);
    });
  });
}
