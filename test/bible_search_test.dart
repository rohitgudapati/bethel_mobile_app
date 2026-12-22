import 'package:bethelprayerhouse/bible/bible_search.dart';
import 'package:bethelprayerhouse/bible/bible_text.dart';
import 'package:flutter_test/flutter_test.dart';

/// 66 books with one or two chapters each; a few real verses where the tests need them.
BibleData _data() {
  final d = [
    for (var b = 0; b < 66; b++) [
      ['Filler verse ${b + 1}.', 'Another filler.']
    ]
  ];
  d[0] = [
    ['In the beginning God created the heaven and the earth.', 'And God said, Let there be light: and there was light.']
  ];
  d[42] = [
    ['In the beginning was the Word.'],
    ['For God so loved the world, that he gave his only begotten Son.', 'A new commandment I give unto you, That ye love one another.'],
  ];
  d[44] = [
    ['Owe no man any thing, but to love one another: for he that loveth another hath fulfilled the law.', 'Love worketh no ill; one another is honoured.']
  ];
  d[61] = [
    ['Beloved, let us love one another: for love is of God.']
  ];
  return d;
}

BibleData _telugu() {
  final d = [
    for (var b = 0; b < 66; b++) [
      ['పూరక వచనము.']
    ]
  ];
  d[42] = [
    ['దేవుడు లోకమును ఎంతో ప్రేమించెను. ప్రతివాడును నశింపక నిత్యజీవము పొందునట్లు.', 'నిన్ను ఎరుగుటయే నిత్య జీవము.']
  ];
  return d;
}

void main() {
  group('references', () {
    test('forgiving ways of writing a verse', () {
      const john316 = SearchRef(42, 3, 16);
      for (final q in ['john 3 16', 'John 3:16', 'jn 3 16', 'jhn 3.16', 'JOHN 3:16']) {
        expect(BibleSearch.reference(q), john316, reason: q);
      }
    });

    test('a whole chapter, numbered books and short names', () {
      expect(BibleSearch.reference('ps 23'), const SearchRef(18, 23));
      expect(BibleSearch.reference('psalm 23:1'), const SearchRef(18, 23, 1));
      expect(BibleSearch.reference('1 cor 13'), const SearchRef(45, 13));
      expect(BibleSearch.reference('1john 4 8'), const SearchRef(61, 4, 8));
      expect(BibleSearch.reference('song of solomon 2'), const SearchRef(21, 2));
      expect(BibleSearch.reference('rom 8:28'), const SearchRef(44, 8, 28));
      expect(BibleSearch.reference('gen 1'), const SearchRef(0, 1));
      expect(BibleSearch.reference('mt 5 9'), const SearchRef(39, 5, 9));
    });

    test('"john" means John; with a number it means the letter', () {
      expect(BibleSearch.reference('john 1')!.book, 42);
      expect(BibleSearch.reference('2 john 1')!.book, 62);
    });

    test('Telugu book names', () {
      expect(BibleSearch.reference('యోహాను 3:16'), const SearchRef(42, 3, 16));
      expect(BibleSearch.reference('1 యోహాను 4'), const SearchRef(61, 4));
      expect(BibleSearch.reference('కీర్తనల 23'), const SearchRef(18, 23));
    });

    test('things that are not references, or do not exist', () {
      expect(BibleSearch.reference('love one another'), isNull);
      expect(BibleSearch.reference('john 22'), isNull); // John has 21 chapters
      expect(BibleSearch.reference('john 3 37'), isNull); // John 3 has 36 verses
      expect(BibleSearch.reference('xyz 3'), isNull);
    });
  });

  group('words', () {
    test('phrase matches come first, then verses with all the words, in Bible order', () {
      final r = BibleSearch.words(_data(), 'love one another');
      expect([for (final h in r.hits) '${h.book}:${h.chapter}:${h.verse}'], ['42:2:2', '44:1:1', '61:1:1', '44:1:2']);
      expect(r.hits.first.phrase, isTrue);
      expect(r.hits.last.phrase, isFalse);
      expect(r.total, 4);
    });

    test('English words match from their start', () {
      final r = BibleSearch.words(_data(), 'love');
      final refs = [for (final h in r.hits) '${h.book}:${h.chapter}:${h.verse}'];
      expect(refs, containsAll(['42:2:1', '44:1:1'])); // "loved", "loveth"
      expect(refs, isNot(contains('61:1:0')));
      expect(BibleSearch.words(_data(), 'oved').total, 0); // not the middle of "loved"
    });

    test('Old and New Testament and one book', () {
      expect(BibleSearch.words(_data(), 'beginning', scope: BibleScope.oldTestament).hits.map((h) => h.book), [0]);
      expect(BibleSearch.words(_data(), 'beginning', scope: BibleScope.newTestament).hits.map((h) => h.book), [42]);
      expect(BibleSearch.words(_data(), 'love', scope: BibleScope.book, book: 44).hits.every((h) => h.book == 44), isTrue);
    });

    test('punctuation and case do not matter', () {
      expect(BibleSearch.words(_data(), 'LIGHT: AND').total, 1);
    });

    test('limit keeps the count', () {
      final r = BibleSearch.words(_data(), 'filler', limit: 5);
      expect(r.hits.length, 5);
      expect(r.total, greaterThan(5));
    });

    test('Telugu words, written together or apart', () {
      final r = BibleSearch.words(_telugu(), 'నిత్యజీవము');
      expect([for (final h in r.hits) h.verse], [1, 2]);
    });

    test('too short or empty finds nothing', () {
      expect(BibleSearch.words(_data(), 'a').total, 0);
      expect(BibleSearch.words(_data(), '  ').total, 0);
    });
  });

  test('highlights cover each word, merged', () {
    const text = 'Beloved, let us love one another: for love is of God.';
    final r = BibleSearch.highlights(text, 'love one');
    expect([for (final (s, e) in r) text.substring(s, e)], ['love', 'one', 'love']);
  });
}
