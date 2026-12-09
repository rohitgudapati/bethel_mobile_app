import 'package:bethelprayerhouse/admin/verse_admin.dart';
import 'package:flutter_test/flutter_test.dart';

/// Verse of the day › Upload a list: references are found in messy lines and checked.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('finds the reference in a line, whatever else is on it', () {
    String? label(String line) {
      final r = findBibleRef(line);
      return r == null ? null : verseRefLabel(r);
    }

    expect(label('Psalm 31:24'), 'Psalm 31:24');
    expect(label('12. Psalms 31:24 – Be of good courage'), 'Psalm 31:24');
    expect(label('• Proverbs 3:5-6'), 'Proverbs 3:5–6');
    expect(label('Today: 1 John 4:4 (KJV)'), '1 John 4:4');
    expect(label('Verses for January'), isNull);
  });

  test('checks each verse against the Bible and says what is wrong', () async {
    final checked = await checkVerseLines(['Psalm 31:24', 'Psalms 151:2', 'Jhon 3:16', 'Psalm 23:99', 'A heading']);
    expect(checked.first.ref, 'Psalm 31:24');
    expect(checked.first.text, contains('good courage'));
    final problems = checked.where((c) => c.problem != null).map((c) => c.line).toList();
    expect(problems, ['Psalms 151:2', 'Jhon 3:16', 'Psalm 23:99'], reason: 'the heading is skipped quietly');
    expect(checked.firstWhere((c) => c.line == 'Psalm 23:99').problem, 'Psalms 23 has 6 verses.');
  });
}
