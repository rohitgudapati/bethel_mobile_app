import '../data/models.dart';
import '../data/repository.dart';
import 'topics.dart';
import '../app/log.dart';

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
    } catch (err, st) {
      logQuietly('catalog:27', err, st);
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

/// Everything the Songs tab shows, built from the per-book catalog files the server makes.
/// The last one is also kept on the phone (catalog_store.dart) so Songs opens instantly.
class SongCatalog {
  SongCatalog({required this.books, required this.albums, required this.albumSongs});
  final List<SongBook> books;

  /// Albums that aren't song books, newest first.
  final List<Album> albums;
  final Map<int, List<Song>> albumSongs;

  List<Song> get allSongs => [for (final b in books) ...b.songs];
  Album? get newest => albums.where((a) => a.isNew).firstOrNull;

  // ---------------------------------------------------------------- kept on the phone

  /// Bump when the saved shape changes; an older saved copy is then ignored.
  static const snapshotVersion = 1;

  Map<String, Object?> toJson() => {
        'v': snapshotVersion,
        'books': [
          for (final b in books)
            {
              'album': _albumJson(b.album),
              'songs': [for (final s in b.songs) _songJson(s)],
              'topics': [for (final t in b.topics) {'en': t.en, 'te': t.te, 'from': t.from, 'to': t.to, 'icon': t.icon}],
            },
        ],
        'albums': [for (final a in albums) _albumJson(a)],
        'albumSongs': {for (final e in albumSongs.entries) '${e.key}': [for (final s in e.value) _songJson(s)]},
      };

  /// Null when [j] isn't a saved catalog of this version (or is damaged).
  static SongCatalog? fromJson(Object? j) {
    if (j is! Map || j['v'] != snapshotVersion) return null;
    try {
      return SongCatalog(
        books: [
          for (final b in j['books'] as List)
            SongBook(
              album: _album(b['album'] as Map),
              songs: [for (final s in b['songs'] as List) _song(s as Map)],
              topics: [for (final t in b['topics'] as List) SongTopic.fromJson(t)].whereType<SongTopic>().toList(),
            ),
        ],
        albums: [for (final a in j['albums'] as List) _album(a as Map)],
        albumSongs: {
          for (final e in (j['albumSongs'] as Map).entries) int.parse(e.key as String): [for (final s in e.value as List) _song(s as Map)],
        },
      );
    } catch (err, st) {
      logQuietly('catalog:93', err, st);
      return null;
    }
  }

  static Map<String, Object?> _albumJson(Album a) => {
        'id': a.id,
        'doc': a.docId,
        't': a.title,
        'img': a.image,
        'ar': a.artist,
        'lang': a.language,
        'n': a.songCount,
        'book': a.isSongBook,
        'new': a.isNew,
        'dates': a.dates,
        if (a.addedOn != null) 'added': a.addedOn!.millisecondsSinceEpoch,
      };

  static Album _album(Map m) => Album(
        id: m['id'] as int,
        docId: m['doc'] as String? ?? '',
        title: m['t'] as String? ?? '',
        image: m['img'] as String? ?? 'assets/church.jpg',
        artist: m['ar'] as String? ?? '',
        language: m['lang'] as String? ?? '',
        songCount: m['n'] as int? ?? 0,
        isSongBook: m['book'] == true,
        isNew: m['new'] == true,
        dates: m['dates'] as String? ?? '',
        addedOn: m['added'] is int ? DateTime.fromMillisecondsSinceEpoch(m['added'] as int) : null,
      );

  static Map<String, Object?> _songJson(Song s) => {
        'id': s.id,
        'n': s.number,
        't': s.title,
        if (s.altTitle.isNotEmpty) 'tt': s.altTitle,
        if (s.reference.isNotEmpty) 'r': s.reference,
        if (s.artist.isNotEmpty) 'ar': s.artist,
        if (s.lyricist.isNotEmpty) 'a': s.lyricist,
        'img': s.image,
        if (s.albumId != null) 'al': s.albumId,
        if (s.albumTitle != null) 'alt': s.albumTitle,
        if (s.lyrics.isNotEmpty) 'ly': s.lyrics,
        if (s.chordKey != null) 'k': s.chordKey,
        if (s.chords != null) 'c': s.chords,
        if (s.audioUrl != null) 'au': s.audioUrl,
      };

  static Song _song(Map m) => Song(
        id: m['id'] as int,
        number: m['n'] as int? ?? 0,
        title: m['t'] as String? ?? '',
        altTitle: m['tt'] as String? ?? '',
        reference: m['r'] as String? ?? '',
        artist: m['ar'] as String? ?? '',
        lyricist: m['a'] as String? ?? '',
        image: m['img'] as String? ?? 'assets/church.jpg',
        albumId: m['al'] as int?,
        albumTitle: m['alt'] as String?,
        lyrics: m['ly'] is Map ? Map<String, String>.from(m['ly'] as Map) : const {},
        chordKey: m['k'] as String?,
        chords: m['c'] as String?,
        audioUrl: m['au'] as String?,
      );

  // ---------------------------------------------------------------- from the server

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
    } catch (err, st) {
      logQuietly('catalog:195', err, st);
    }
    return {
      ...draftTopics,
      for (final e in remote.entries) e.key: [for (final j in e.value) SongTopic.fromJson(j)].whereType<SongTopic>().toList(),
    };
  }
}
