import 'package:chirp_journal/services/search_index.dart';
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
}
