import 'package:chirp_journal/services/search_index.dart';
import 'package:chirp_journal/services/vault/vault_service.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:chirp_journal/widgets/search_results.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

void main() {
  testWidgets('mood chip opens a picker bound to the filters', (tester) async {
    final filters = const SearchFilters().obs;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SearchFilterBar(filters: filters)),
      ),
    );
    expect(find.text('Mood'), findsOneWidget);

    await tester.tap(find.text('Mood'));
    await tester.pumpAndSettle();
    expect(find.text('Filter by mood'), findsOneWidget);

    await tester.tap(find.text('Great'));
    await tester.tap(find.text('Calm'));
    await tester.pump();
    expect(filters.value.moods, {5});
    expect(filters.value.feelings, {'calm'});

    await tester.tap(find.text('Clear'));
    await tester.pump();
    expect(filters.value.moods, isEmpty);
    expect(filters.value.feelings, isEmpty);
  });

  testWidgets('chip shows how many mood filters are active', (tester) async {
    final filters = const SearchFilters(moods: {4, 5}, feelings: {'calm'}).obs;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SearchFilterBar(filters: filters)),
      ),
    );
    expect(find.text('Mood · 3'), findsOneWidget);
  });

  testWidgets('Rant and Tea chips toggle the kind filter', (tester) async {
    final filters = const SearchFilters().obs;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Obx(() {
            filters.value;
            return SearchFilterBar(filters: filters);
          }),
        ),
      ),
    );
    await tester.tap(find.text('Rant'));
    await tester.pump();
    expect(filters.value.kinds, {'rant'});
    await tester.tap(find.text('Tea'));
    await tester.pump();
    expect(filters.value.kinds, {'rant', 'tea'});
    await tester.tap(find.text('Rant'));
    await tester.pump();
    expect(filters.value.kinds, {'tea'});
  });

  testWidgets('People chip picks names used in entries', (tester) async {
    searchIndex.value = [
      SearchDocument.fromSource(
        const SearchSource(
          id: 'a',
          json: null,
          labels: [],
          address: null,
          timestamp: null,
          hasPhoto: false,
          hasVideo: false,
          hasAudio: false,
          favorite: false,
          pinned: false,
          kind: 'tea',
          people: ['Sam', 'Ana'],
        ),
      ),
    ];
    addTearDown(searchIndex.clear);
    final filters = const SearchFilters().obs;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SearchFilterBar(filters: filters)),
      ),
    );
    await tester.tap(find.text('People'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sam'));
    await tester.pump();
    expect(filters.value.people, {'Sam'});
    await tester.tap(find.text('Clear'));
    await tester.pump();
    expect(filters.value.people, isEmpty);
  });

  group('Vault chip', () {
    tearDown(() => VaultService.instance = VaultService());

    Future<Rx<SearchFilters>> show(
      WidgetTester tester,
      VaultState state,
    ) async {
      VaultService.instance = VaultService()..state.value = state;
      final filters = const SearchFilters().obs;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Obx(() {
              filters.value;
              return SearchFilterBar(filters: filters);
            }),
          ),
        ),
      );
      return filters;
    }

    testWidgets('while unlocked it filters to vault entries', (tester) async {
      final filters = await show(tester, VaultState.unlocked);
      await tester.ensureVisible(find.text('Vault'));
      await tester.tap(find.text('Vault'));
      await tester.pump();
      expect(filters.value.vaultOnly, isTrue);
    });

    testWidgets('not shown while locked', (tester) async {
      await show(tester, VaultState.locked);
      expect(find.text('Vault'), findsNothing);
    });
  });
}
