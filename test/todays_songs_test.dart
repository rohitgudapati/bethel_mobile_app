import 'package:bethelprayerhouse/admin/todays_songs_admin.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/home/home_order.dart';
import 'package:bethelprayerhouse/songs/todays_songs.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => setTestNow(null));

  test('shown from 6 PM the evening before until the end of the service day', () {
    final w = setlistWindow(DateTime(2027, 1, 3));
    expect(w.from, DateTime(2027, 1, 2, 18));
    expect(w.until, DateTime(2027, 1, 4));
    expect(setlistId(DateTime(2027, 1, 3, 10)), '2027-01-03');
  });

  test('on Home the songs sit right under the verse', () {
    final o = orderHome(HomeSignals(now: DateTime(2027, 1, 3, 9), songs: true, triviaTotal: 5));
    expect(o.indexOf(HomeSection.todaysSongs), o.indexOf(HomeSection.verse) + 1);
  });

  testWidgets('published songs show on Sunday, open from their book; not before Saturday 6 PM', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final repo = MockRepository();
    final state = AppState(repository: repo)..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
    late List<Song> zion;
    await tester.runAsync(() async => zion = await repo.songsForAlbum(10));
    final a = zion.first, b = zion[1];
    final w = setlistWindow(DateTime(2027, 1, 3));
    await tester.runAsync(() => repo.admin.save(
          'setlists',
          '2027-01-03',
          {
            'title': 'Sunday worship',
            'date': DateTime(2027, 1, 3),
            'showFrom': w.from,
            'showUntil': w.until,
            'published': true,
            'songs': [
              for (final s in [a, b]) SetlistSong(songId: s.id, albumId: 10, number: s.number, title: s.title, altTitle: s.altTitle).toMap(),
            ],
          },
          summary: 'Set today’s songs',
        ));
    Setlist? list;
    setTestNow(DateTime(2027, 1, 2, 17));
    await tester.runAsync(() async => list = await repo.todaysSongs());
    expect(list, isNull, reason: 'not before Saturday 6 PM');
    setTestNow(DateTime(2027, 1, 3, 9));
    await tester.runAsync(() async => list = await repo.todaysSongs());
    expect(list?.songs.length, 2);

    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(theme: BethelTheme.light(), home: Scaffold(body: Padding(padding: const EdgeInsets.all(20), child: TodaysSongsCard(setlist: list!)))),
    ));
    await tester.pumpAndSettle();
    expect(find.text('TODAY’S SONGS · 2'), findsOneWidget);
    expect(find.text('${a.number}'), findsOneWidget);
    await tester.tap(find.text('See all'));
    await tester.pumpAndSettle();
    expect(find.text('Today’s songs'), findsOneWidget);
    expect(find.text('Sunday worship · Sunday, January 3'), findsOneWidget);
    await tester.tap(find.text(setlistTitle(list!.songs.first)).last);
    // The demo book loads after a short pause: let its timer run, then the page opens.
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(milliseconds: 400));
    }
    await tester.pumpAndSettle();
    expect(find.text('Today’s songs'), findsNothing, reason: 'the song opened over the list');
  });
}
