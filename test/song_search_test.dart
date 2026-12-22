import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/songs/catalog.dart';
import 'package:bethelprayerhouse/songs/song_search.dart';
import 'package:flutter_test/flutter_test.dart';

Song _song(int id, int n, String title, {String alt = '', String en = '', String te = ''}) => Song(
      id: id,
      number: n,
      title: title,
      altTitle: alt,
      artist: '',
      image: '',
      lyrics: {if (en.isNotEmpty) 'English': en, if (te.isNotEmpty) 'Telugu': te},
    );

SongCatalog _catalog() => SongCatalog(
      books: [
        SongBook(
          album: const Album(id: 1, title: 'Songs of Zion', image: '', isSongBook: true),
          topics: const [],
          songs: [
            _song(1, 47, 'Sthuthi Paadutake', alt: 'స్తుతి పాడుటకే', te: 'స్తుతి పాడుటకే\nనా యేసు'),
            _song(2, 112, 'Santhosham', alt: 'సంతోషం'),
            _song(3, 203, 'Aaradhana', alt: 'ఆరాధన', te: 'ఆరాధన ఆరాధన\nనా స్తుతి పాత్రుడా'),
          ],
        ),
        SongBook(
          album: const Album(id: 2, title: 'Bethel English Songs', image: '', isSongBook: true),
          topics: const [],
          songs: [
            _song(4, 12, 'Amazing Grace', en: 'Amazing grace! how sweet the sound\nThat saved a wretch like me!'),
            _song(5, 31, 'It Is Well with My Soul', en: 'When peace, like a river, attendeth my way,\nWhen sorrows like sea billows roll'),
            _song(6, 47, 'Blessed Assurance', en: 'Blessed assurance, Jesus is mine!'),
          ],
        ),
      ],
      albums: const [],
      albumSongs: const {},
    );

List<int> _ids(List<SongHit> l) => [for (final h in l) h.song.id];

void main() {
  group('Telugu in English letters', () {
    test('Telugu script becomes the letters people type', () {
      expect(SongSearch.teluguToLatin('స్తుతి'), 'stuti');
      expect(SongSearch.teluguToLatin('సంతోషం'), 'santosham');
      expect(SongSearch.teluguToLatin('ఆరాధన'), 'aaraadhana');
    });

    test('sthuthi, stuti and stoti all find స్తుతి', () {
      for (final q in ['sthuthi', 'stuti', 'stoti', 'STHUTHI', 'స్తుతి']) {
        expect(_ids(SongSearch.search(_catalog(), q).titles), contains(1), reason: q);
      }
    });

    test('santhosham and santosham both find సంతోషం', () {
      expect(_ids(SongSearch.search(_catalog(), 'santosham').titles), [2]);
      expect(_ids(SongSearch.search(_catalog(), 'santhosham').titles), [2]);
    });
  });

  test('a number finds that song in every book, numbers only', () {
    final h = SongSearch.search(_catalog(), '47');
    expect(_ids(h.numbers), [1, 6]);
    expect(h.titles, isEmpty);
  });

  test('punctuation and spaces do not matter', () {
    expect(_ids(SongSearch.search(_catalog(), 'itiswell').titles), [5]);
    expect(_ids(SongSearch.search(_catalog(), 'it is well!').titles), [5]);
  });

  test('the first line finds the song, with the line shown', () {
    final h = SongSearch.search(_catalog(), 'when peace like a river');
    expect(_ids(h.firstLines), [5]);
    expect(h.firstLines.first.line, contains('When peace, like a river'));
    expect(h.titles, isEmpty);
  });

  test('other lyrics come after titles and first lines', () {
    final h = SongSearch.search(_catalog(), 'sorrows like sea');
    expect(_ids(h.lyrics), [5]);
    expect(h.lyrics.first.line, contains('sorrows'));
  });

  test('titles rank above lyric matches; exact and starting titles first', () {
    final h = SongSearch.search(_catalog(), 'aradhana');
    expect(_ids(h.titles), [3]);
    final s = SongSearch.search(_catalog(), 'stuti');
    expect(_ids(s.titles), [1]);
    expect(_ids(s.lyrics), [3]); // "నా స్తుతి పాత్రుడా"
  });

  test('small typos still find a title when nothing else matches', () {
    final h = SongSearch.search(_catalog(), 'amazng grase');
    expect(h.titles, isEmpty);
    expect(_ids(h.close), [4]);
    // Doubled letters don't matter, so this is a plain title match.
    expect(SongSearch.search(_catalog(), 'blesed asurance').first!.song.id, 6);
  });

  test('no close matches for short or unrelated words', () {
    expect(SongSearch.search(_catalog(), 'qwrtpk').isEmpty, isTrue);
    expect(SongSearch.search(_catalog(), 'xq').close, isEmpty);
    expect(SongSearch.search(_catalog(), '   ').isEmpty, isTrue);
  });

  test('first() opens the best match', () {
    expect(SongSearch.search(_catalog(), 'amazing').first!.song.id, 4);
  });
}
