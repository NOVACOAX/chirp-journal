import 'dart:io';

import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/screens/settings/clip_settings.dart';
import 'package:chirp_journal/services/clip_service.dart';
import 'package:chirp_journal/services/clips.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/journal_harness.dart';

void main() {
  final h = JournalHarness();
  final now = DateTime(2026, 12, 12, 18, 30);

  setUp(() async {
    await h.setUp();
    ClipSettings.useMemoryStore();
    ClipService.instance.clock = () => now;
  });
  tearDown(h.tearDown);

  /// A trimmed clip waiting in the cache, as the trim screen leaves it.
  String trimmed(String name) {
    final f = File('${h.dir.path}/$name')..writeAsBytesSync([1, 2, 3]);
    return f.path;
  }

  String videoPath(String name) => '${h.dir.path}/media/videos/$name';

  test('saveClip creates a clip entry with one video', () async {
    final src = trimmed('t.mp4');
    final entry = await ClipService.instance.saveClip(now, src);
    expect(entry.isClip, isTrue);
    expect(entry.videos, hasLength(1));
    expect(entry.videos!.single, startsWith('clip_2026-12-12_'));
    expect(File(videoPath(entry.videos!.single)).existsSync(), isTrue);
    expect(File(src).existsSync(), isFalse);
    expect(clipEntriesList.map((e) => e.id), [entry.id]);
    expect(journalEntriesList, isEmpty);
    // * Made here (for streak celebrations), but no mood question.
    expect(NewEntries.isCreated(entry.id!), isTrue);
    expect(NewEntries.isNew(entry.id!), isFalse);
  });

  test('saveClip for a past day keeps it on that day', () async {
    final day = DateTime(2026, 12, 10);
    final entry = await ClipService.instance.saveClip(day, trimmed('t.mp4'));
    expect(clipForDay(clipEntriesList, day)!.id, entry.id);
    expect(entry.timestamp!.day, 10);
  });

  test('saveClip tombstones every clip of that day', () async {
    final day = DateTime(2026, 12, 12);
    final a = await h.save(
      JournalModel(
        id: 'a',
        timestamp: DateTime(2026, 12, 12, 9),
        videos: ['clip_a.mp4'],
        kind: clipKind,
      ),
    );
    final b = await h.save(
      JournalModel(
        id: 'b',
        timestamp: DateTime(2026, 12, 12, 10),
        videos: ['clip_b.mp4'],
        kind: clipKind,
      ),
    );
    final before = journalBox.get('a')!.updatedAt;
    final c = await ClipService.instance.saveClip(day, trimmed('t.mp4'));
    expect(journalBox.get(a.id)!.isDeleted, isTrue);
    expect(journalBox.get(b.id)!.isDeleted, isTrue);
    expect(journalBox.get('a')!.updatedAt.isAfter(before), isTrue);
    expect(clipEntriesList.map((e) => e.id), [c.id]);
  });

  test('deleteClip tombstones all of that day', () async {
    final day = DateTime(2026, 12, 11);
    await ClipService.instance.saveClip(day, trimmed('t1.mp4'));
    await h.save(
      JournalModel(
        id: 'other',
        timestamp: DateTime(2026, 12, 11, 7),
        videos: ['clip_o.mp4'],
        kind: clipKind,
      ),
    );
    await ClipService.instance.deleteClip(day);
    expect(clipsOnDay(clipEntriesList, day), isEmpty);
    expect(journalBox.get('other')!.isDeleted, isTrue);
  });

  test('clipLengthMs', () {
    expect(clipLengthMs(3000, 1), 1000);
    expect(clipLengthMs(3000, 5), 3000);
    expect(clipLengthMs(7400, 5), 5000);
    expect(clipLengthMs(2500, 3), 2000);
    expect(clipLengthMs(800, 1), 0);
  });

  test('clipSeconds defaults to 1 and clamps to 1..5', () {
    expect(ClipSettings.clipSeconds, 1);
    ClipSettings.clipSeconds = 9;
    expect(ClipSettings.clipSeconds, 5);
    ClipSettings.clipSeconds = 0;
    expect(ClipSettings.clipSeconds, 1);
    ClipSettings.clipSeconds = 3;
    expect(ClipSettings.clipSeconds, 3);
  });

  testWidgets('clip length slider', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: ClipSettingsScreen()));
    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.min, 1);
    expect(slider.max, 5);
    expect(slider.divisions, 4);
    expect(find.text('1 second'), findsOneWidget);
    slider.onChanged!(3);
    await tester.pump();
    expect(find.text('3 seconds'), findsOneWidget);
    expect(ClipSettings.clipSeconds, 3);
  });
}
