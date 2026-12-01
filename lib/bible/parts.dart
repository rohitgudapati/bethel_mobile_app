import 'bible_text.dart';

/// Groups the 66 books the way trivia stats show them.
const bibleParts = ['Gospels', 'Law (Gen–Deut)', 'History', 'Letters', 'Psalms & wisdom', 'Prophets', 'Revelation'];

String biblePart(int book) {
  if (book <= 4) return 'Law (Gen–Deut)';
  if (book <= 16) return 'History';
  if (book <= 21) return 'Psalms & wisdom';
  if (book <= 38) return 'Prophets';
  if (book <= 42) return 'Gospels';
  if (book == 43) return 'History';
  if (book <= 64) return 'Letters';
  return 'Revelation';
}

/// The part of the Bible a reference like "1 Kings 6:38" is in, or null.
String? biblePartOf(String? reference) {
  final r = parseBibleRef(reference);
  return r == null ? null : biblePart(r.book);
}
