import 'dart:io';

import 'package:bethelprayerhouse/bible/books.dart';
import 'package:bethelprayerhouse/bible/commentary.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a chapter: outline, sections, whole-chapter sections end at the last verse', () {
    final c = parseCommentaryChapter({
      'o': [
        ["Christ's discourse with Nicodemus.", '1-21'],
        ["John's testimony.", '22-36'],
      ],
      's': [
        [1, 21, 'Nicodemus was afraid.\n\nBirth is the beginning of life.'],
        [22, 36, 'John was a faithful witness.'],
      ],
    }, 42, 3);
    expect(c.outline.first, ("Christ's discourse with Nicodemus.", '1-21'));
    expect(c.sectionFor(16)!.from, 1);
    expect(c.sectionFor(30)!.from, 22);
    expect(c.sections.first.paragraphs, hasLength(2));

    final whole = parseCommentaryChapter({
      'o': [],
      's': [
        [1, 0, 'All of it.']
      ],
    }, 18, 23); // Psalm 23 has 6 verses
    expect(whole.sections.single.to, 6);
    expect(whole.sectionFor(4)!.text, 'All of it.');
  });

  test('long paragraphs are split after sentences, nothing lost', () {
    final long = List.generate(40, (i) => 'Sentence number $i is here, and it says something true.').join(' ');
    final parts = splitLongParagraph(long);
    expect(parts.length, greaterThan(2));
    expect(parts.every((p) => p.endsWith('.')), isTrue);
    expect(parts.join(' ').replaceAll(RegExp(r'\s+'), ' '), long);
    expect(splitLongParagraph('Short one.'), ['Short one.']);
  });

  test('the bundled commentary covers every chapter of the Bible', () {
    final data = decodeCommentary(File('assets/bible/mhcc.json.gz').readAsBytesSync());
    expect(data, hasLength(66));
    for (final b in bibleBooks) {
      expect(data[b.index], hasLength(b.chapters), reason: b.name);
      for (final c in data[b.index]) {
        expect(c.sections, isNotEmpty, reason: b.name);
      }
    }
    final john3 = data[42][2];
    expect(john3.sectionFor(16)!.text, contains('Nicodemus'));
    expect(john3.outline, isNotEmpty);
  });
}
