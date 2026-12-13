import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/home/home_rows.dart';
import 'package:chirp_journal/screens/other/entry_list.dart';
import 'package:chirp_journal/services/home_rows.dart';
import 'package:chirp_journal/services/moods.dart';
import 'package:chirp_journal/widgets/mood/mood_face.dart';
import 'package:chirp_journal/widgets/vault/vault_lock_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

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

  group('EntryCard mood colour', () {
    Future<void> pump(
      WidgetTester tester,
      JournalModel entry, {
      ThemeData? theme,
    }) async {
      await tester.pumpWidget(
        GetMaterialApp(
          theme: theme,
          home: Scaffold(
            body: SizedBox(
              width: 200,
              height: 270,
              child: EntryCard(entry: entry, today: today),
            ),
          ),
        ),
      );
    }

    Material cardMaterial(WidgetTester tester) => tester.widget<Material>(
      find
          .descendant(
            of: find.byType(EntryCard),
            matching: find.byType(Material),
          )
          .first,
    );

    ColorScheme scheme(WidgetTester tester) =>
        Theme.of(tester.element(find.byType(EntryCard))).colorScheme;

    JournalModel entry({int? mood, List<String> feelings = const []}) =>
        JournalModel(
          id: 'e',
          timestamp: DateTime(2026, 12, 6, 9),
          mood: mood,
          feelings: feelings,
        );

    testWidgets('card without photo uses the mood colour', (tester) async {
      await pump(tester, entry(mood: 5));
      expect(
        cardMaterial(tester).color,
        moodTint(const Color(0xFFD0500E), scheme(tester).surface),
      );
    });

    testWidgets('dark theme tints with the dark mood colour', (tester) async {
      await pump(
        tester,
        entry(mood: 5),
        theme: ThemeData(brightness: Brightness.dark),
      );
      expect(
        cardMaterial(tester).color,
        moodTint(const Color(0xFFE8692A), scheme(tester).surface),
      );
    });

    testWidgets('a feelings-only entry uses its feeling colour', (
      tester,
    ) async {
      await pump(tester, entry(feelings: ['calm']));
      expect(
        cardMaterial(tester).color,
        moodTint(const Color(0xFFEE9A5C), scheme(tester).surface),
      );
    });

    testWidgets('text on a tinted card uses onSurface', (tester) async {
      await pump(tester, entry(mood: 4));
      final style = tester.widget<Text>(find.text('No text')).style;
      expect(style?.color, scheme(tester).onSurface.withValues(alpha: 0.7));
      expect(
        tester.widget<Text>(find.text('Yesterday')).style?.color,
        scheme(tester).onSurface.withValues(alpha: 0.85),
      );
    });

    testWidgets('an entry without a mood keeps the old colour', (tester) async {
      await pump(tester, entry());
      expect(cardMaterial(tester).color, scheme(tester).primary);
      expect(
        tester.widget<Text>(find.text('Yesterday')).style?.color,
        Colors.white.withValues(alpha: 0.85),
      );
    });

    testWidgets('semantics name the mood', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(tester, entry(mood: 4));
      expect(find.bySemanticsLabel(RegExp(r'Mood: Good')), findsOneWidget);
      await pump(tester, entry());
      expect(find.bySemanticsLabel(RegExp('Mood:')), findsNothing);
      handle.dispose();
    });
  });

  group('EntryListWidget mood mark', () {
    // * The 60 px date column overflows with the test font; see
    // * home_pinned_test.dart.
    Future<void> pump(WidgetTester tester, JournalModel entry) async {
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('RenderFlex overflowed')) {
          return;
        }
        original?.call(details);
      };
      addTearDown(() => FlutterError.onError = original);
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(body: EntryListWidget(entry: entry)),
        ),
      );
      await tester.pump();
    }

    testWidgets('a scored entry shows its face', (tester) async {
      final handle = tester.ensureSemantics();
      await pump(
        tester,
        JournalModel(id: 'e', timestamp: DateTime(2026, 12, 6, 9), mood: 4),
      );
      expect(find.byType(MoodFace), findsOneWidget);
      expect(tester.widget<MoodFace>(find.byType(MoodFace)).score, 4);
      expect(find.bySemanticsLabel(RegExp('Mood: Good')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('feelings only show a dot in the feeling colour', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pump(
        tester,
        JournalModel(
          id: 'e',
          timestamp: DateTime(2026, 12, 6, 9),
          feelings: ['sad'],
        ),
      );
      expect(find.byType(MoodFace), findsNothing);
      final dot = find.byKey(const ValueKey('mood-dot'));
      expect(dot, findsOneWidget);
      expect(tester.getSize(dot), const Size(12, 12));
      expect(
        (tester.widget<Container>(dot).decoration as BoxDecoration).color,
        const Color(0xFF7FA9E8),
      );
      expect(find.bySemanticsLabel(RegExp('Mood: Sad')), findsOneWidget);
      handle.dispose();
    });

    testWidgets('no mood, no mark', (tester) async {
      await pump(
        tester,
        JournalModel(id: 'e', timestamp: DateTime(2026, 12, 6, 9)),
      );
      expect(find.byType(MoodFace), findsNothing);
      expect(find.byKey(const ValueKey('mood-dot')), findsNothing);
    });
  });

  group('EntryListWidget kind mark', () {
    Future<void> pump(WidgetTester tester, JournalModel entry) async {
      final original = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('RenderFlex overflowed')) {
          return;
        }
        original?.call(details);
      };
      addTearDown(() => FlutterError.onError = original);
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(body: EntryListWidget(entry: entry)),
        ),
      );
      await tester.pump();
    }

    testWidgets('a rant shows a flame', (tester) async {
      await pump(
        tester,
        JournalModel(
          id: 'e',
          timestamp: DateTime(2026, 12, 6, 9),
          kind: 'rant',
        ),
      );
      expect(find.byIcon(Icons.local_fire_department_outlined), findsOneWidget);
      expect(find.byIcon(Icons.emoji_food_beverage_outlined), findsNothing);
    });

    testWidgets('tea shows a cup', (tester) async {
      await pump(
        tester,
        JournalModel(id: 'e', timestamp: DateTime(2026, 12, 6, 9), kind: 'tea'),
      );
      expect(find.byIcon(Icons.emoji_food_beverage_outlined), findsOneWidget);
      expect(find.byIcon(Icons.local_fire_department_outlined), findsNothing);
    });

    testWidgets('a normal entry shows neither', (tester) async {
      await pump(
        tester,
        JournalModel(id: 'e', timestamp: DateTime(2026, 12, 6, 9)),
      );
      expect(find.byIcon(Icons.local_fire_department_outlined), findsNothing);
      expect(find.byIcon(Icons.emoji_food_beverage_outlined), findsNothing);
    });

    testWidgets('a Home card shows the mark too', (tester) async {
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 160,
              height: 220,
              child: EntryCard(
                entry: JournalModel(
                  id: 'e',
                  timestamp: DateTime(2025, 12, 7, 9),
                  kind: 'rant',
                ),
                today: today,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byIcon(Icons.local_fire_department_outlined), findsOneWidget);
    });

    testWidgets('a vault entry row shows a lock', (tester) async {
      await pump(
        tester,
        JournalModel(
          id: 'e',
          timestamp: DateTime(2026, 12, 6, 9),
          kind: 'rant',
          privacyLevel: 2,
        ),
      );
      expect(find.byType(VaultLockIcon), findsOneWidget);
      expect(find.byIcon(Icons.local_fire_department_outlined), findsOneWidget);
    });

    testWidgets('an entry outside the vault has no lock', (tester) async {
      await pump(
        tester,
        JournalModel(id: 'e', timestamp: DateTime(2026, 12, 6, 9)),
      );
      expect(find.byType(VaultLockIcon), findsNothing);
    });

    testWidgets('a vault Home card shows a lock and says so', (tester) async {
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(
        GetMaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 160,
              height: 220,
              child: EntryCard(
                entry: JournalModel(
                  id: 'e',
                  timestamp: DateTime(2025, 12, 7, 9),
                  privacyLevel: 2,
                ),
                today: today,
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(VaultLockIcon), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('In the vault')), findsOneWidget);
      semantics.dispose();
    });
  });
}
