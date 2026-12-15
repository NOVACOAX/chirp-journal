import 'package:chirp_journal/services/sync/sync_backend.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, Object?> _p(
  String name,
  int u, {
  String notes = '',
  bool deleted = false,
}) => {'name': name, 'notes': notes, 'u': u, if (deleted) 'deleted': true};

void main() {
  test("two phones' edits merge by updatedAt", () {
    final a = {'p1': _p('Sam', 10, notes: 'old'), 'p2': _p('Jo', 50)};
    final b = {'p1': _p('Sam', 20, notes: 'new'), 'p3': _p('Alex', 5)};
    final m = mergePeople(a, b);
    expect(m['p1']!['notes'], 'new');
    expect(m.keys, containsAll(['p1', 'p2', 'p3']));
  });

  test('deleted persona stays deleted', () {
    final a = {'p1': _p('Sam', 30, deleted: true)};
    final b = {'p1': _p('Sam', 20, notes: 'edited earlier')};
    expect(mergePeople(a, b)['p1']!['deleted'], isTrue);
    expect(mergePeople(b, a)['p1']!['deleted'], isTrue);
    // * Same time: the tombstone wins.
    final c = {'p1': _p('Sam', 30, notes: 'same time')};
    expect(mergePeople(c, a)['p1']!['deleted'], isTrue);
  });

  test('payload round trip', () {
    final people = {
      'p1': _p('Sam', 10),
      'never:alex': {'name': 'Alex', 'u': 4, 'never': true},
    };
    final at = DateTime.utc(2026, 1, 2);
    final read = peopleFromPayload(peoplePayload(people, at))!;
    expect(read.people, people);
    expect(read.updatedAt, at);
    expect(peopleFromPayload({'kind': 'badges'}), isNull);
    expect(peopleRecordId, 'stats-people');
  });
}
