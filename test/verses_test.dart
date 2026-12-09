import 'package:bethelprayerhouse/bible/bible_text.dart';
import 'package:bethelprayerhouse/data/daily_verses.dart';
import 'package:flutter_test/flutter_test.dart';

/// The daily verse list, checked again on every build: the script that made it already
/// checked these, and this test makes sure nothing slipped in since.
void main() {
  test('at least a year of verses, none twice', () {
    expect(dailyVerseRefs.length, greaterThanOrEqualTo(365), reason: "at least a year of verses");
    expect(dailyVerseRefs.toSet().length, dailyVerseRefs.length);
  });

  test('the same book never comes two days in a row', () {
    String book(String r) => r.substring(0, r.lastIndexOf(' '));
    for (var i = 1; i < dailyVerseRefs.length; i++) {
      expect(book(dailyVerseRefs[i]), isNot(book(dailyVerseRefs[i - 1])), reason: 'day ${i + 1}: ${dailyVerseRefs[i]}');
    }
  });

  testWidgets('every verse is in both bundled Bibles and fits the card', (tester) async {
    await tester.runAsync(() async {
      await BibleText.load(BibleVersion.kjv);
      await BibleText.load(BibleVersion.te);
      for (final r in [...dailyVerseRefs, ...fixedVerses.values]) {
        final ref = parseBibleRef(r);
        expect(ref, isNotNull, reason: '$r doesn’t parse');
        expect(ref!.to - ref.from, lessThanOrEqualTo(2), reason: '$r is more than 3 verses');
        final en = await biblePassage(BibleVersion.kjv, ref);
        final te = await biblePassage(BibleVersion.te, ref);
        expect(en?.trim(), isNotEmpty, reason: '$r is missing in the KJV');
        expect(te?.trim(), isNotEmpty, reason: '$r is missing in the Telugu Bible');
        expect(en!.split(RegExp(r'\s+')).length, lessThanOrEqualTo(60), reason: '$r is too long for the card');
      }
    });
  });

  test('day 1 is December 1, 2026; the list then repeats', () {
    expect(builtInVerse(DateTime(2026, 12, 1)).reference, dailyVerseRefs.first);
    expect(builtInVerse(DateTime(2026, 12, 2)).reference, dailyVerseRefs[1]);
    final again = DateTime(2026, 12, 1).add(Duration(days: dailyVerseRefs.length));
    final d = DateTime(again.year, again.month, again.day);
    if (fixedVerseFor(d) == null) expect(builtInVerse(d).reference, dailyVerseRefs.first);
  });

  test('Easter dates', () {
    expect(easterSunday(2025), DateTime(2025, 4, 20));
    expect(easterSunday(2026), DateTime(2026, 4, 5));
    expect(easterSunday(2027), DateTime(2027, 3, 28));
    expect(easterSunday(2030), DateTime(2030, 4, 21));
  });

  test('fixed verses: New Year, Good Friday, Easter, Christmas', () {
    expect(builtInVerse(DateTime(2026, 12, 25)).reference, 'Luke 2:11');
    expect(builtInVerse(DateTime(2027, 1, 1)).reference, 'Isaiah 43:18–19');
    expect(builtInVerse(DateTime(2027, 3, 26)).reference, 'Isaiah 53:5');
    expect(builtInVerse(DateTime(2027, 3, 28)).reference, 'Matthew 28:6');
    expect(fixedVerseFor(DateTime(2027, 3, 27)), isNull);
  });
}
