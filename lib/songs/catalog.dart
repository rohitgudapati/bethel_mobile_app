import '../data/models.dart';
import '../data/repository.dart';
import 'topics.dart';

/// A section of a song book, by number range (as the printed book is organised).
class SongTopic {
  const SongTopic({required this.en, required this.te, required this.from, required this.to, this.icon = 'music'});
  final String en;
  final String te;
  final int from;
  final int to;
  final String icon;

  bool contains(Song s) => s.number >= from && s.number <= to;
  String get range => '$from–$to';

  static SongTopic? fromJson(Object? j) {
    if (j is! Map) return null;
    try {
      return SongTopic(
        en: j['en'] as String,
        te: (j['te'] as String?) ?? '',
        from: (j['from'] as num).toInt(),
        to: (j['to'] as num).toInt(),
        icon: (j['icon'] as String?) ?? 'music',
      );
    } catch (_) {
      return null;
    }
  }
}

/// A numbered song book (Songs of Zion, Bethel English Songs).
class SongBook {
  SongBook({required this.album, required this.songs, required this.topics});
  final Album album;
  final List<Song> songs;
  final List<SongTopic> topics;

  List<Song> inTopic(SongTopic t) => songs.where(t.contains).toList();
}

/// Everything the Songs tab shows. Today it's built from the repository and a bundled topics
/// file; once Firebase is set up it comes from the per-book catalog files the server builds
/// (see docs/firebase-setup.md), cached on the phone.
class SongCatalog {
  SongCatalog({required this.books, required this.albums, required this.albumSongs});
  final List<SongBook> books;

  /// Albums that aren't song books, newest first.
  final List<Album> albums;
  final Map<int, List<Song>> albumSongs;

  List<Song> get allSongs => [for (final b in books) ...b.songs];
  Album? get newest => albums.where((a) => a.isNew).firstOrNull;

  static Future<SongCatalog> load(BethelRepository repo) async {
    final all = await repo.albums();
    final bookAlbums = all.where((a) => a.isSongBook).toList();
    final albums = all.where((a) => !a.isSongBook).toList()
      ..sort((x, y) => (y.addedOn ?? DateTime(2000)).compareTo(x.addedOn ?? DateTime(2000)));
    final newAlbums = albums.where((a) => a.isNew).toList();
    // Everything at the same time: the topics, every book and every new album (they used to
    // load one after another, so the Songs page waited for the sum of them all).
    final results = await Future.wait<Object>([
      _topics(repo),
      for (final a in bookAlbums) repo.songsForAlbum(a.id),
      for (final a in newAlbums) repo.songsForAlbum(a.id),
    ]);
    final topics = results[0] as Map<String, List<SongTopic>>;
    final books = <SongBook>[
      for (var i = 0; i < bookAlbums.length; i++)
        SongBook(
          album: bookAlbums[i],
          songs: (List<Song>.of(results[1 + i] as List<Song>))..sort((x, y) => x.number.compareTo(y.number)),
          topics: topics[bookAlbums[i].title] ?? const [],
        ),
    ];
    final albumSongs = <int, List<Song>>{
      for (var i = 0; i < newAlbums.length; i++) newAlbums[i].id: results[1 + bookAlbums.length + i] as List<Song>,
    };
    return SongCatalog(books: books, albums: albums, albumSongs: albumSongs);
  }

  /// Topics set in Firestore (songBooks/{id}.topics) win; otherwise the ranges built into the app.
  static Future<Map<String, List<SongTopic>>> _topics(BethelRepository repo) async {
    Map<String, List<Map<String, dynamic>>> remote = const {};
    try {
      remote = await repo.songTopics();
    } catch (_) {}
    return {
      ...draftTopics,
      for (final e in remote.entries) e.key: [for (final j in e.value) SongTopic.fromJson(j)].whereType<SongTopic>().toList(),
    };
  }
}
