import 'package:bethelprayerhouse/admin/song_searches_admin.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/songs/catalog.dart';
import 'package:bethelprayerhouse/songs/song_search.dart';
import 'package:flutter_test/flutter_test.dart';

Song _song(int id, int n, String title, {String reference = '', List<String> refs = const []}) =>
    Song(id: id, number: n, title: title, artist: '', image: '', reference: reference, refs: refs);

SongCatalog _catalog() => SongCatalog(
      books: [
        SongBook(
          album: const Album(id: 1, title: 'Songs of Zion', image: '', isSongBook: true),
          topics: const [],
          songs: [
            _song(1, 1, 'Yehova naa kaapari', reference: 'Psalm 23'),
            _song(2, 2, 'Stuthinchudi Yehovanu', reference: 'Psalm 150'),
            _song(3, 3, 'Sarva bhoojanulaaraa', refs: ['Psalm 100', 'Psalm 95:1']),
            _song(4, 118, 'Uthsaaha dhvani cheyudi', reference: 'Psalm 100:1-2'),
            _song(5, 9, 'Kalvari', reference: 'John 19:17'),
          ],
        ),
      ],
      albums: const [],
      albumSongs: const {},
    );

void main() {
  test('“psalm 100”: songs on it first, then other psalms', () {
    final h = SongScripture.search(_catalog(), 'psalm 100')!;
    expect(h.label, 'Psalm 100');
    expect([for (final x in h.exact) x.song.number], [3, 118]);
    expect([for (final x in h.sameBook) x.song.number], [1, 2], reason: 'by chapter: 23, then 150');
  });

  test('short and Telugu names work too', () {
    expect(SongScripture.search(_catalog(), 'ps 100')!.exact.length, 2);
    expect(SongScripture.search(_catalog(), 'కీర్తనలు 23')?.exact.single.song.number, 1);
  });

  test('no song on that psalm: songs from Psalms', () {
    final h = SongScripture.search(_catalog(), 'psalm 119')!;
    expect(h.exact, isEmpty);
    expect(h.sameBook.length, 4);
    expect(h.bookName, 'Psalms');
  });

  test('a verse matches its chapter tag; ordinary words and numbers are not references', () {
    expect(SongScripture.search(_catalog(), 'psalm 100:2')!.exact.length, 2);
    expect(SongScripture.search(_catalog(), 'kalvari'), isNull);
    expect(SongScripture.search(_catalog(), '47'), isNull);
  });

  test('search counts: top, found %, and the ones that found nothing', () {
    final s = SongSearchStats([('yesu', true), ('psalm 23', true), ('yesu', true), ('kalvari prema', false), ('kalvari prema', false)]);
    expect((s.total, s.foundPercent), (5, 60));
    expect(s.top.first, ('kalvari prema', 2));
    expect(s.missing, [('kalvari prema', 2)]);
  });
}
