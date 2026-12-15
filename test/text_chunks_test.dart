import 'package:chirp_journal/services/ai/text_chunks.dart';
import 'package:chirp_journal/services/search_index.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('chunkText splits 450 words into 3 overlapping chunks', () {
    final text = [for (var i = 0; i < 450; i++) 'w$i'].join(' ');
    final chunks = chunkText(text);
    expect(chunks.length, 3);
    expect(chunks[0].split(' ').first, 'w0');
    expect(chunks[0].split(' ').length, 200);
    expect(chunks[1].split(' ').first, 'w170');
    expect(chunks[2].split(' ').last, 'w449');
  });

  test('short and empty text', () {
    expect(chunkText('  one two  '), ['one two']);
    expect(chunkText('   '), isEmpty);
  });

  test('entryIndexText adds mood, feelings, labels, people and place', () {
    const s = SearchSource(
      id: 'a',
      json: '[{"insert":"Beach day\\n"}]',
      labels: ['summer'],
      address: 'Brighton',
      timestamp: null,
      hasPhoto: false,
      hasVideo: false,
      hasAudio: false,
      favorite: false,
      pinned: false,
      mood: 5,
      feelings: ['grateful'],
      people: ['Sam'],
    );
    final text = entryIndexText(s);
    for (final part in [
      'Beach day',
      'Great',
      'Grateful',
      'summer',
      'Sam',
      'Brighton',
    ]) {
      expect(text, contains(part));
    }
  });
}
