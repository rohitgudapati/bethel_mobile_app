import 'dart:async';
import 'dart:convert';

import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/screens/songs_screen.dart';
import 'package:bethelprayerhouse/songs/catalog.dart';
import 'package:bethelprayerhouse/songs/catalog_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  test('the catalog kept on the phone comes back exactly as it was saved', () async {
    final c = await SongCatalog.load(_SlowRepo());
    final back = SongCatalog.fromJson(jsonDecode(jsonEncode(c.toJson())))!;
    expect([for (final b in back.books) b.album.title], [for (final b in c.books) b.album.title]);
    expect([for (final b in back.books) b.album.isSongBook], everyElement(isTrue));
    expect([for (final s in back.books.first.songs) (s.id, s.number, s.title)], [for (final s in c.books.first.songs) (s.id, s.number, s.title)]);
    expect(back.albums.single.isNew, isTrue);
    expect(back.albums.single.addedOn, DateTime(2026, 12, 1));
    expect(back.albumSongs[4], hasLength(2));
  });

  test('a saved copy with lyrics, chords and topics keeps all of them', () {
    final c = SongCatalog(
      books: [
        SongBook(
          album: const Album(id: 1, title: 'Songs of Zion', image: 'assets/church.jpg', isSongBook: true, songCount: 1),
          songs: const [
            Song(id: 7, number: 12, title: 'Grace', altTitle: 'కృప', artist: '', image: 'assets/church.jpg', albumId: 1, albumTitle: 'Songs of Zion', lyrics: {'Telugu': 'te', 'English': 'en'}, chordKey: 'G', chords: 'G C D'),
          ],
          topics: const [SongTopic(en: 'Praise', te: 'స్తుతి', from: 1, to: 40)],
        ),
      ],
      albums: const [],
      albumSongs: const {},
    );
    final s = SongCatalog.fromJson(jsonDecode(jsonEncode(c.toJson())))!.books.single;
    expect(s.songs.single.lyrics, {'Telugu': 'te', 'English': 'en'});
    expect(s.songs.single.altTitle, 'కృప');
    expect(s.songs.single.chords, 'G C D');
    expect(s.topics.single.range, '1–40');
  });

  test('an old or damaged saved copy is ignored, not shown', () {
    expect(SongCatalog.fromJson(null), isNull);
    expect(SongCatalog.fromJson({'v': 0, 'books': []}), isNull);
    expect(SongCatalog.fromJson({'v': SongCatalog.snapshotVersion, 'books': 'oops'}), isNull);
  });

  group('Songs tab', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    Widget app(MockRepository repo, SongCatalogStore store) => AppScope(
          state: AppState(repository: repo),
          child: MaterialApp(theme: BethelTheme.light(), home: Scaffold(body: SongsScreen(store: store))),
        );

    testWidgets('opens instantly from the copy on the phone, then shows the fresh songs', (tester) async {
      final saved = SongCatalog.fromJson(jsonDecode(jsonEncode((await tester.runAsync(() => SongCatalog.load(_SlowRepo())))!.toJson())))!;
      final repo = _GatedRepo();
      final store = MemorySongCatalogStore(saved);
      await tester.pumpWidget(app(repo, store));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'no waiting for the server');
      expect(find.text('Songs of Zion'), findsWidgets);
      expect(find.text('Hymns Added Today'), findsNothing);

      repo.gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Hymns Added Today'), findsWidgets, reason: 'the fresh catalog replaced the saved one');
      expect(store.writes, 1);
      expect(store.saved!.books.map((b) => b.album.title), contains('Hymns Added Today'));
    });

    testWidgets('with no saved copy and no connection, Try again loads the songs', (tester) async {
      final repo = _GatedRepo()..fail = true;
      final store = MemorySongCatalogStore();
      await tester.pumpWidget(app(repo, store));
      repo.gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t load songs'), findsOneWidget);

      repo.fail = false;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t load songs'), findsNothing);
      expect(find.text('Hymns Added Today'), findsWidgets);
    });

    testWidgets('offline with a saved copy: the saved songs stay, no error', (tester) async {
      final saved = (await tester.runAsync(() => SongCatalog.load(_SlowRepo())))!;
      final repo = _GatedRepo()..fail = true;
      await tester.pumpWidget(app(repo, MemorySongCatalogStore(saved)));
      repo.gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Couldn’t load songs'), findsNothing);
      expect(find.text('Songs of Zion'), findsWidgets);
    });

    testWidgets('pull down to refresh fetches the songs again', (tester) async {
      final repo = _GatedRepo();
      repo.gate.complete();
      await tester.pumpWidget(app(repo, MemorySongCatalogStore()));
      await tester.pumpAndSettle();
      final before = repo.albumReads;
      await tester.fling(find.byType(CustomScrollView), const Offset(0, 400), 1000);
      await tester.pumpAndSettle();
      expect(repo.albumReads, before + 1);
    });
  });
}


/// The server, held back until [gate] opens; a new book was added since the saved copy.
class _GatedRepo extends MockRepository {
  final gate = Completer<void>();
  bool fail = false;
  int albumReads = 0;

  @override
  Future<List<Album>> albums() async {
    albumReads++;
    await gate.future;
    if (fail) throw StateError('offline');
    return const [
      Album(id: 1, title: 'Songs of Zion', image: 'assets/church.jpg', isSongBook: true),
      Album(id: 5, title: 'Hymns Added Today', image: 'assets/church.jpg', isSongBook: true),
    ];
  }

  @override
  Future<Map<String, List<Map<String, dynamic>>>> songTopics() async => const {};

  @override
  Future<List<Song>> songsForAlbum(int albumId) async => [
        Song(id: albumId * 10 + 1, number: 1, title: 'One', artist: '', image: 'assets/church.jpg'),
      ];
}
