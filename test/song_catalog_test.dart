import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/songs/catalog.dart';
import 'package:flutter_test/flutter_test.dart';

/// Three song books and one new album, each taking a while to load, counting how many load at once.
class _SlowRepo extends MockRepository {
  int inFlight = 0, maxInFlight = 0, topicReads = 0;

  @override
  Future<List<Album>> albums() async => [
        const Album(id: 1, title: 'Songs of Zion', image: '', isSongBook: true),
        const Album(id: 2, title: 'Bethel English Songs', image: '', isSongBook: true),
        const Album(id: 3, title: 'Christmas Carols', image: '', isSongBook: true),
        Album(id: 4, title: 'Special Meetings 2026', image: '', isNew: true, addedOn: DateTime(2026, 12, 1)),
      ];

  @override
  Future<Map<String, List<Map<String, dynamic>>>> songTopics() async {
    topicReads++;
    return const {};
  }

  @override
  Future<List<Song>> songsForAlbum(int albumId) async {
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    await Future<void>.delayed(const Duration(milliseconds: 50));
    inFlight--;
    // Out of order on purpose: the catalog sorts by number.
    return [
      Song(id: albumId * 10 + 2, number: 2, title: 'Two', artist: '', image: ''),
      Song(id: albumId * 10 + 1, number: 1, title: 'One', artist: '', image: ''),
    ];
  }
}

void main() {
  test('the Songs page loads every book and new album at the same time', () async {
    final repo = _SlowRepo();
    final c = await SongCatalog.load(repo);
    expect(repo.maxInFlight, 4, reason: '3 books + 1 new album together, not one after another');
    expect(repo.topicReads, 1);
    expect([for (final b in c.books) b.album.title], ['Songs of Zion', 'Bethel English Songs', 'Christmas Carols']);
    expect([for (final s in c.books.first.songs) s.number], [1, 2]);
    expect(c.albumSongs[4], hasLength(2));
    expect(c.albums.single.title, 'Special Meetings 2026');
  });
}
