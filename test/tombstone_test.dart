import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/journal_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('markDeleted', () {
    test('keeps id and dates, drops content', () {
      final now = DateTime(2025, 1, 10);
      final entry = JournalModel(
        id: 'e1',
        json: '[{"insert":"secret\\n"}]',
        images: ['a.jpg'],
        videos: ['b.mp4'],
        audio: ['c.m4a'],
        labels: ['x'],
        latitude: 1,
        longitude: 2,
        address: 'Home',
        timestamp: DateTime(2024, 1, 1),
        favorite: true,
        mood: 4,
        pinned: true,
        backgroundId: 'bg',
        promptId: 'p',
      )..markDeleted(now);

      expect(entry.id, 'e1');
      expect(entry.timestamp, DateTime(2024, 1, 1));
      expect(entry.deletedAt, now);
      expect(entry.updatedAt, now);
      expect(entry.isDeleted, isTrue);
      expect(entry.json, isNull);
      expect(entry.images, isEmpty);
      expect(entry.videos, isEmpty);
      expect(entry.audio, isEmpty);
      expect(entry.labels, isEmpty);
      expect(entry.latitude, isNull);
      expect(entry.longitude, isNull);
      expect(entry.address, isNull);
      expect(entry.favorite, isFalse);
      expect(entry.pinned, isFalse);
      expect(entry.mood, isNull);
      expect(entry.backgroundId, isNull);
      expect(entry.promptId, isNull);
    });
  });

  test('markDeleted clears sealed and updateDays', () {
    final entry = JournalModel(
      id: 'e1',
      privacyLevel: 2,
      sealed: 'v:abc',
      updateDays: [20261201],
    )..markDeleted(DateTime(2026, 12, 13));
    expect(entry.sealed, isNull);
    expect(entry.updateDays, isEmpty);
  });

  test('liveEntries leaves out tombstones', () {
    final entries = [
      JournalModel(id: 'live'),
      JournalModel(id: 'gone')..markDeleted(DateTime(2025)),
    ];
    expect(liveEntries(entries).map((e) => e.id), ['live']);
  });

  test('expiredTombstoneIds returns only tombstones past their lifetime', () {
    final now = DateTime(2025, 6, 1);
    const lifetime = JournalModel.tombstoneLifetime;
    const day = Duration(days: 1);
    final entries = [
      JournalModel(id: 'live'),
      JournalModel(id: 'recent')..markDeleted(now.subtract(lifetime - day)),
      JournalModel(id: 'old')..markDeleted(now.subtract(lifetime + day)),
    ];
    expect(expiredTombstoneIds(entries, now), ['old']);
  });

  group('JSON round trip', () {
    test('new fields survive toJson and chirpEntryFromJson', () {
      final original = JournalModel(
        id: 'e1',
        timestamp: DateTime(2024, 1, 1),
        updatedAt: DateTime(2024, 2, 2),
        deletedAt: DateTime(2024, 3, 3),
        mood: 2,
        pinned: true,
        backgroundId: 'bg',
        promptId: 'p',
        privacyLevel: 1,
      );
      final parsed = chirpEntryFromJson(original.toJson())!;
      expect(parsed.updatedAt, DateTime(2024, 2, 2));
      expect(parsed.deletedAt, DateTime(2024, 3, 3));
      expect(parsed.mood, 2);
      expect(parsed.pinned, isTrue);
      expect(parsed.backgroundId, 'bg');
      expect(parsed.promptId, 'p');
      expect(parsed.privacyLevel, 1);
    });

    test('exports from before Phase 1 get defaults', () {
      final parsed = chirpEntryFromJson({
        'id': 'e1',
        'timestamp': '2024-01-01T00:00:00.000',
      })!;
      expect(parsed.updatedAt, DateTime(2024, 1, 1));
      expect(parsed.deletedAt, isNull);
      expect(parsed.pinned, isFalse);
      expect(parsed.privacyLevel, 0);
    });

    test('fromJson reads the new fields', () {
      final parsed = JournalModel.fromJson(
        JournalModel(id: 'e1', pinned: true, mood: 1).toJson(),
      );
      expect(parsed.pinned, isTrue);
      expect(parsed.mood, 1);
    });
  });

  test('an import restores ids that are tombstoned locally', () {
    final local = [JournalModel(id: 'gone')..markDeleted(DateTime(2025))];
    final toWrite = entriesToMerge(
      imported: [
        JournalModel(id: 'gone'),
        JournalModel(id: 'new'),
      ],
      existing: local,
    );
    expect(toWrite.map((e) => e.id), ['gone', 'new']);
    expect(toWrite.first.isDeleted, isFalse);
  });
}
