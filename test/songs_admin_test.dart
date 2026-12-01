import 'package:bethelprayerhouse/admin/admin_store.dart';
import 'package:bethelprayerhouse/admin/songs_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Church admin, part 2: song books, songs and meeting albums.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  AppState admin() => AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Pastor', email: 'p@example.com'));
  Widget app(AppState state, Widget home) => AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: home));
  Finder scrollable() => find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first;

  Future<void> reveal(WidgetTester tester, Finder f, {double delta = 200}) async {
    await tester.scrollUntilVisible(f, delta, scrollable: scrollable());
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
  }

  Future<void> settle(WidgetTester tester) async {
    // The demo's song books load from bundled files in real time.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 600)));
    await tester.pumpAndSettle();
  }

  testWidgets('song books and albums are listed', (tester) async {
    phone(tester);
    await tester.pumpWidget(app(admin(), const SongsAdminScreen()));
    await settle(tester);
    expect(find.text('Songs of Zion'), findsOneWidget);
    expect(find.text('Bethel English Songs'), findsOneWidget);
    await tester.tap(find.text('Albums'));
    await tester.pumpAndSettle();
    expect(find.text('Special Meetings 2026'), findsOneWidget);
    expect(find.textContaining('5 songs'), findsWidgets);
  });

  testWidgets('add a song: a taken number is refused, a free one is saved', (tester) async {
    phone(tester);
    final state = admin();
    // The demo's books come from files that may not ship with tests: make sure song 1 exists.
    await tester.runAsync(() => state.repo.admin.save('songs', 'bethel-english-1', {'bookId': 'bethel-english', 'number': 1, 'title': 'First song'}, summary: 'test'));
    await tester.pumpWidget(app(state, const SongEditScreen(bookId: 'bethel-english', bookTitle: 'Bethel English Songs', nextNumber: 500)));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    expect(tester.widget<TextFormField>(fields.at(0)).controller!.text, '500', reason: 'starts at the next free number');
    await tester.enterText(fields.at(2), 'Great is Thy faithfulness');
    await tester.enterText(fields.at(4), 'Great is Thy faithfulness, O God my Father');

    await tester.enterText(fields.at(0), '1');
    await reveal(tester, find.text('Save song'));
    await tester.tap(find.text('Save song'));
    await settle(tester);
    expect(find.textContaining('Number 1 is already taken'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    final number = find.descendant(of: find.byKey(const ValueKey('song-number')), matching: find.byType(TextFormField));
    await reveal(tester, number, delta: -200);
    await tester.enterText(number, '500');
    await reveal(tester, find.text('Save song'));
    await tester.tap(find.text('Save song'));
    await settle(tester);
    late AdminDoc? saved;
    await tester.runAsync(() async => saved = await state.repo.admin.get('songs', 'bethel-english-500'));
    expect(saved?.str('title'), 'Great is Thy faithfulness');
    expect((saved?.data['lyrics'] as Map)['English'], 'Great is Thy faithfulness, O God my Father');
  });

  testWidgets('a new song made inside an album lives only there, and the Songs tab shows it', (tester) async {
    phone(tester);
    final state = admin();
    late AdminDoc album;
    late int before;
    await tester.runAsync(() async {
      album = (await state.repo.admin.get('albums', 'special-meetings-2026'))!;
      final albums = await state.repo.albums();
      before = (await state.repo.songsForAlbum(albums.firstWhere((a) => a.title == 'Special Meetings 2026').id)).length;
    });
    await tester.pumpWidget(app(state, AlbumEditScreen(existing: album)));
    await settle(tester);
    expect(find.text('Songs · 5'), findsOneWidget);

    await reveal(tester, find.text('New song (not in any book)'), delta: 200);
    await tester.tap(find.text('New song (not in any book)'));
    await tester.pumpAndSettle();
    expect(find.text('Adding to Special Meetings 2026'), findsOneWidget);
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'Our New Song');
    await tester.enterText(fields.at(2), 'A brand new song for the meetings');
    await reveal(tester, find.text('Add to album'), delta: 200);
    await tester.tap(find.text('Add to album'));
    await settle(tester);

    await reveal(tester, find.text('Our New Song'), delta: -200);
    expect(find.text('Only in an album'), findsOneWidget);
    await reveal(tester, find.text('Songs · 6'), delta: -200);
    await reveal(tester, find.text('Save album'), delta: 200);
    await tester.tap(find.text('Save album'));
    await settle(tester);

    late List<Song> songs;
    await tester.runAsync(() async {
      final albums = await state.repo.albums();
      songs = await state.repo.songsForAlbum(albums.firstWhere((a) => a.title == 'Special Meetings 2026').id);
    });
    expect(songs.length, before + 1);
    expect(songs.last.title, 'Our New Song');
    expect(songs.last.number, 0, reason: 'not in a book, so no number');
  });
}
