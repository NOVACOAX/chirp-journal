import 'dart:convert';
import 'dart:io';

import 'package:chirp_journal/services/analytics.dart';
import 'package:chirp_journal/services/app_actions.dart';
import 'package:chirp_journal/services/controllers.dart';
import 'package:chirp_journal/services/new_entries.dart';
import 'package:chirp_journal/services/share_intake.dart';
import 'package:chirp_journal/shared/variables.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'support/journal_harness.dart';

void main() {
  group('pure helpers', () {
    test('sharedBodyText puts the subject first', () {
      expect(sharedBodyText('https://x.io', 'Title'), 'Title\nhttps://x.io');
      expect(sharedBodyText(null, 'Title'), 'Title');
      expect(sharedBodyText('  ', null), isNull);
      expect(sharedBodyText(null, null), isNull);
    });

    test('sharedBodyText skips a subject the text starts with', () {
      expect(
        sharedBodyText('Title of page https://x.io', 'Title of page'),
        'Title of page https://x.io',
      );
    });

    test('sharedDeltaJson links web addresses', () {
      final ops = jsonDecode(sharedDeltaJson('see https://x.io now')) as List;
      expect(ops, [
        {'insert': 'see '},
        {
          'insert': 'https://x.io',
          'attributes': {'link': 'https://x.io'},
        },
        {'insert': ' now\n'},
      ]);
    });

    test('sharedDeltaJson keeps plain text and ends in a newline', () {
      final ops = jsonDecode(sharedDeltaJson('hello')) as List;
      expect(ops, [
        {'insert': 'hello\n'},
      ]);
    });

    test('selectTypeForMime', () {
      expect(selectTypeForMime('image/jpeg'), FileSelectType.image);
      expect(selectTypeForMime('video/mp4'), FileSelectType.video);
      expect(selectTypeForMime('audio/ogg'), FileSelectType.audio);
      expect(selectTypeForMime('application/pdf'), isNull);
    });

    test('payload from the native map', () {
      final p = SharedPayload.fromMap({
        'text': 'hi',
        'subject': null,
        'files': [
          {'path': '/a.jpg', 'mime': 'image/jpeg'},
        ],
        'failed': 1,
      });
      expect(p.text, 'hi');
      expect(p.files.single.mime, 'image/jpeg');
      expect(p.failed, 1);
      expect(p.isEmpty, isFalse);
      expect(SharedPayload.fromMap({'files': []}).isEmpty, isTrue);
    });
  });

  group('making the entry', () {
    final h = JournalHarness();
    final opened = <String>[];
    final skipped = <int>[];

    setUp(() async {
      await h.setUp();
      opened.clear();
      skipped.clear();
      AppActions.open = (id) async => opened.add(id);
      AppActions.onShareSkipped = skipped.add;
      AppActions.beforeShare = () async {};
      Analytics.debugEvents = (_, _) {};
    });
    tearDown(() async {
      AppActions.resetShareForTest();
      await h.tearDown();
    });

    String temp(String name) {
      final f = File('${Directory.systemTemp.path}/share_test_$name')
        ..writeAsBytesSync([1, 2, 3]);
      return f.path;
    }

    testWidgets('share makes one entry with text and media', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.runAsync(() async {
        AppActions.handleShare(
          SharedPayload(
            text: 'Look https://x.io',
            subject: 'A page',
            files: [
              SharedFile(temp('a.jpg'), 'image/jpeg'),
              SharedFile(temp('b.png'), 'image/png'),
              SharedFile(temp('c.mp4'), 'video/mp4'),
            ],
          ),
        );
        await AppActions.shareDone;
      });
      final entries = journalEntriesList;
      expect(entries, hasLength(1));
      final e = entries.single;
      expect(e.images, hasLength(2));
      expect(e.videos, hasLength(1));
      expect(e.json, contains('A page'));
      expect(e.json, contains('"link":"https://x.io"'));
      expect(NewEntries.isNew(e.id!), isTrue);
      expect(opened, [e.id]);
      expect(skipped, isEmpty);
    });

    testWidgets('share with nothing readable makes no entry', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.runAsync(() async {
        AppActions.handleShare(
          const SharedPayload(
            files: [SharedFile('/nope/missing.jpg', 'image/jpeg')],
            failed: 1,
          ),
        );
        await AppActions.shareDone;
      });
      expect(journalEntriesList, isEmpty);
      expect(opened, isEmpty);
      expect(skipped, [2]);
    });

    testWidgets('cold start share waits for journal', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      Get.delete<JournalEntriesController>(force: true);
      await tester.runAsync(() async {
        AppActions.handleShare(const SharedPayload(text: 'later'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      expect(journalBox.values, isEmpty);
      h.openJournal();
      await tester.runAsync(() async {
        AppActions.journalReady();
        await AppActions.shareDone;
      });
      expect(journalEntriesList, hasLength(1));
    });

    testWidgets('share is handled once', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox()));
      await tester.runAsync(() async {
        AppActions.handleShare(const SharedPayload(text: 'once'));
        AppActions.journalReady();
        AppActions.journalReady();
        await AppActions.shareDone;
      });
      expect(journalEntriesList, hasLength(1));
      expect(opened, hasLength(1));
    });
  });
}
