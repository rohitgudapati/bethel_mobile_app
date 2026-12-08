import 'package:bethelprayerhouse/admin/admin_store.dart';
import 'package:bethelprayerhouse/admin/songs_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Church admin › a song book › Add songs › From existing songs: separate copies.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  AdminDoc song(String book, int n, String title, {Map<String, Object?> extra = const {}}) => AdminDoc('$book-$n', {
        'bookId': book,
        'number': n,
        'title': title,
        'lyrics': {'English': '$title, verse one'},
        ...extra,
      });

  group('helpers', () {
    test('the next number is one more than the highest', () {
      expect(nextSongNumber(const []), 1);
      expect(nextSongNumber([song('b', 3, 'A'), song('b', 7, 'B'), song('b', 5, 'C')]), 8);
    });

    test('the numbering line reads naturally', () {
      expect(numberingText(12, 0, 'Carols'), 'Pick the songs to add.');
      expect(numberingText(12, 1, 'Carols'), 'It’ll be number 12 in Carols.');
      expect(numberingText(12, 2, 'Carols'), 'They’ll be numbered 12 and 13 in Carols.');
      expect(numberingText(12, 3, 'Carols'), 'They’ll be numbered 12, 13 and 14 in Carols.');
      expect(numberingText(12, 5, 'Carols'), 'They’ll be numbered 12 to 16 in Carols.');
    });

    test('already in this book: copied before, or the same title', () {
      final here = [
        song('xmas', 1, 'Silent Night', extra: {'sourceSongId': 'zion-2', 'sourceBookId': 'zion'}),
        song('xmas', 2, 'O Holy Night'),
      ];
      expect(alreadyInBook(song('zion', 2, 'Silent night (Telugu)'), here), isTrue, reason: 'copied from it');
      expect(alreadyInBook(song('english', 9, '  o holy   night '), here), isTrue, reason: 'same title');
      expect(alreadyInBook(song('english', 4, 'Joy to the World'), here), isFalse);
    });
  });

  test('copies get new numbers and source ids, and editing one leaves the original alone', () async {
    final store = MemoryAdminStore(seeds: {
      'songBooks': () => const [
            AdminDoc('zion', {'title': 'Songs of Zion', 'order': 0}),
            AdminDoc('xmas', {'title': 'Christmas Carols 2026', 'order': 1}),
          ],
      'songs': () => [
            song('zion', 1, 'Joy to the World', extra: {'altTitle': 'Telugu title', 'chordKey': 'D', 'lyricist': 'Isaac Watts', 'reference': 'Psalm 98'}),
            song('zion', 2, 'Silent Night'),
            song('xmas', 1, 'Away in a Manger'),
            song('xmas', 4, 'The First Noel'),
          ],
    });
    final book = (await store.get('songBooks', 'xmas'))!;
    final bookSongs = await store.list('songs', where: {'bookId': 'xmas'});
    final picked = [(await store.get('songs', 'zion-2'))!, (await store.get('songs', 'zion-1'))!];

    final ids = await copySongsIntoBook(store, book: book, bookSongs: bookSongs, picked: picked, bookTitles: const {'zion': 'Songs of Zion'});
    expect(ids, ['xmas-5', 'xmas-6'], reason: 'numbered after the highest (4), in the order picked');

    final silent = (await store.get('songs', 'xmas-5'))!;
    expect(silent.str('title'), 'Silent Night');
    expect(silent.integer('number'), 5);
    expect(silent.str('bookId'), 'xmas');
    expect(silent.str('sourceSongId'), 'zion-2');
    expect(silent.str('sourceBookId'), 'zion');
    final joy = (await store.get('songs', 'xmas-6'))!;
    expect(joy.str('altTitle'), 'Telugu title');
    expect(joy.str('chordKey'), 'D');
    expect(joy.str('lyricist'), 'Isaac Watts');
    expect(joy.str('reference'), 'Psalm 98');
    expect((joy.data['lyrics'] as Map)['English'], 'Joy to the World, verse one');

    expect((await store.history()).first.str('summary'), 'Added 2 songs to Christmas Carols 2026 from Songs of Zion');

    // Editing the copy (and even its lyrics map in memory) doesn't change the original.
    (joy.data['lyrics'] as Map)['English'] = 'changed in memory';
    await store.save('songs', 'xmas-6', {'title': 'Joy to the World (carol)', 'lyrics': {'English': 'New words'}}, summary: 'test');
    final original = (await store.get('songs', 'zion-1'))!;
    expect(original.str('title'), 'Joy to the World');
    expect((original.data['lyrics'] as Map)['English'], 'Joy to the World, verse one');
    expect((await store.list('songs', where: {'bookId': 'zion'})).length, 2, reason: 'nothing added to the source book');
  });

  testWidgets('a book: Add songs › From existing songs adds copies, already-there songs are disabled', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Pastor', email: 'p@example.com'));
    final store = state.repo.admin;
    late AdminDoc book;
    await tester.runAsync(() async {
      await store.save('songBooks', 'carols', {'title': 'Carol Book', 'language': 'English', 'order': 2, 'songCount': 3}, summary: 'test');
      await store.save('songBooks', 'christmas-2026', {'title': 'Christmas Carols 2026', 'language': 'English', 'order': 3, 'songCount': 1}, summary: 'test');
      for (final (n, t) in [(1, 'Joy Test Carol'), (2, 'Silent Test Carol'), (3, 'Holy Test Carol')]) {
        await store.save('songs', 'carols-$n', {'bookId': 'carols', 'number': n, 'title': t, 'lyrics': {'English': '$t words'}}, summary: 'test');
      }
      await store.save('songs', 'christmas-2026-1', {
        'bookId': 'christmas-2026',
        'number': 1,
        'title': 'Silent Test Carol',
        'lyrics': {'English': 'Silent Test Carol words'},
        'sourceSongId': 'carols-2',
        'sourceBookId': 'carols',
      }, summary: 'test');
      book = (await store.get('songBooks', 'christmas-2026'))!;
    });

    Future<void> settle() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: SongBookAdminScreen(book: book))));
    await settle();
    expect(find.text('1. Silent Test Carol'), findsOneWidget);
    expect(find.text('Copied from Carol Book'), findsOneWidget, reason: 'admins see where a copy came from');

    await tester.tap(find.text('Add songs'));
    await tester.pumpAndSettle();
    expect(find.text('Add songs to this book'), findsOneWidget);
    expect(find.text('New song'), findsOneWidget);
    expect(find.text('Type or paste the words'), findsOneWidget);
    expect(find.text('From existing songs'), findsOneWidget);
    expect(find.textContaining('separate copies'), findsOneWidget);

    await tester.tap(find.text('From existing songs'));
    await settle();
    expect(find.text('Add from existing songs'), findsOneWidget);
    expect(find.text('All books'), findsOneWidget);
    expect(find.text('Pick the songs to add.'), findsOneWidget);
    FilledButton addButton() => tester.widget<FilledButton>(find.byType(FilledButton));
    expect(addButton().onPressed, isNull, reason: 'nothing picked yet');

    await tester.enterText(find.byType(TextField), 'test carol');
    await tester.pumpAndSettle();
    expect(find.text('Carol Book · #2 · already in this book'), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(find.byKey(const ValueKey('pick-carols-2'))).onChanged, isNull);
    expect(find.text('Christmas Carols 2026 · #1'), findsNothing, reason: 'this book’s own songs aren’t offered');

    await tester.tap(find.text('Silent Test Carol'));
    await tester.pumpAndSettle();
    expect(find.text('Add songs'), findsOneWidget, reason: 'a disabled row can’t be picked');

    await tester.tap(find.text('Holy Test Carol'));
    await tester.tap(find.text('Joy Test Carol'));
    await tester.pumpAndSettle();
    expect(find.text('They’ll be numbered 2 and 3 in Christmas Carols 2026.'), findsOneWidget);
    expect(find.text('Add 2 songs'), findsOneWidget);
    expect(addButton().onPressed, isNotNull);

    await tester.tap(find.text('Add 2 songs'));
    await settle();
    expect(find.text('Add songs to this book'), findsNothing);
    expect(find.text('2. Holy Test Carol'), findsOneWidget, reason: 'numbered in the order picked');
    expect(find.text('3. Joy Test Carol'), findsOneWidget);
    expect(find.text('Copied from Carol Book'), findsNWidgets(3));

    late AdminDoc? holy, joy, original;
    late List<AdminDoc> log;
    await tester.runAsync(() async {
      holy = await store.get('songs', 'christmas-2026-2');
      joy = await store.get('songs', 'christmas-2026-3');
      await store.save('songs', 'christmas-2026-3', {'title': 'Joy (edited copy)'}, summary: 'test');
      original = await store.get('songs', 'carols-1');
      log = await store.history();
    });
    expect(holy?.str('sourceSongId'), 'carols-3');
    expect(holy?.str('sourceBookId'), 'carols');
    expect(holy?.str('bookId'), 'christmas-2026');
    expect((holy?.data['lyrics'] as Map)['English'], 'Holy Test Carol words');
    expect(joy?.integer('number'), 3);
    expect(original?.str('title'), 'Joy Test Carol', reason: 'editing a copy doesn’t change the original');
    expect(log.map((d) => d.str('summary')), contains('Added 2 songs to Christmas Carols 2026 from Carol Book'));

    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  });
}
