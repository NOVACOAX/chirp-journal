import 'package:chirp_journal/models/journal_model.dart';
import 'package:chirp_journal/services/backgrounds.dart';
import 'package:flutter_test/flutter_test.dart';

JournalModel _entry({
  int? mood,
  List<String> feelings = const [],
  String? backgroundId,
}) =>
    JournalModel(id: 'e1', mood: mood, backgroundId: backgroundId)
      ..feelings = [...feelings];

void main() {
  test('setting off gives null', () {
    expect(moodScene(_entry(mood: 4), settingOn: false), isNull);
  });

  test('none gives null', () {
    expect(
      moodScene(_entry(mood: 4, backgroundId: backgroundNone), settingOn: true),
      isNull,
    );
  });

  test('no mood gives null', () {
    expect(moodScene(_entry(), settingOn: true), isNull);
  });

  test('unknown feelings only gives null', () {
    expect(moodScene(_entry(feelings: ['zesty']), settingOn: true), isNull);
  });

  test('unknown backgroundId is automatic', () {
    final scene = moodScene(
      _entry(mood: 2, backgroundId: 'style-x'),
      settingOn: true,
    );
    expect(scene?.score, 2);
  });

  test('score wins over feelings', () {
    final scene = moodScene(
      _entry(mood: 2, feelings: ['happy']),
      settingOn: true,
    )!;
    expect(scene.score, 2);
    expect(scene.feelings, ['happy']);
  });

  test('feelings only uses first known feeling', () {
    final scene = moodScene(
      _entry(feelings: ['zesty', 'sad', 'happy']),
      settingOn: true,
    )!;
    expect(scene.score, 2);
    expect(scene.feelings, ['sad', 'happy']);
  });

  test('at most three feelings', () {
    final scene = moodScene(
      _entry(mood: 4, feelings: ['happy', 'excited', 'proud', 'loved', 'calm']),
      settingOn: true,
    )!;
    expect(scene.feelings, ['happy', 'excited', 'proud']);
  });

  test('seed is stable', () {
    expect(stableSeed('abc'), stableSeed('abc'));
    expect(stableSeed('abc'), isNot(stableSeed('abd')));
    expect(stableSeed(''), 0x811c9dc5);
  });

  test('scene seed comes from id', () {
    final scene = moodScene(_entry(mood: 5), settingOn: true)!;
    expect(scene.seed, stableSeed('e1'));
  });

  test('scenes with the same values are equal', () {
    final a = moodScene(_entry(mood: 4, feelings: ['calm']), settingOn: true);
    final b = moodScene(_entry(mood: 4, feelings: ['calm']), settingOn: true);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
  });
}
