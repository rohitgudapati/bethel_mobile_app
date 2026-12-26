import 'package:bethelprayerhouse/app/account_sync.dart';
import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/app/theme.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/year/year_log.dart';
import 'package:bethelprayerhouse/year/year_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => setTestNow(null));

  test('shown Dec 20 – Jan 6 for the year ending', () {
    expect(recapYear(DateTime(2027, 12, 19)), isNull);
    expect(recapYear(DateTime(2027, 12, 20)), 2027);
    expect(recapYear(DateTime(2028, 1, 6)), 2027);
    expect(recapYear(DateTime(2028, 1, 7)), isNull);
  });

  test('no recap for 2026: the app was new that December', () {
    expect(recapYear(DateTime(2026, 12, 26)), isNull);
    expect(recapYear(DateTime(2027, 1, 3)), isNull);
  });

  test('days, chapters, the top song, the longest run, and two phones together', () {
    final a = YearLog()
      ..openedChapter(42, 3, DateTime(2027, 3, 1))
      ..openedChapter(42, 3, DateTime(2027, 3, 2))
      ..openedChapter(18, 23, DateTime(2027, 3, 3))
      ..openedSong(47, '47 · Yehova naa kaapari', DateTime(2027, 3, 3))
      ..openedSong(47, '47 · Yehova naa kaapari', DateTime(2027, 3, 9))
      ..openedSong(3, '3 · Sarva bhoojanulaaraa', DateTime(2027, 3, 9))
      ..prayed(11, DateTime(2027, 3, 9));
    final s = a.of(2027);
    expect(s.days.length, 4);
    expect(s.chapters.length, 2);
    expect(s.topSong, '47 · Yehova naa kaapari');
    expect(s.longestRun, 3);
    final b = YearLog()
      ..openedChapter(0, 1, DateTime(2027, 3, 4))
      ..prayed(12, DateTime(2027, 3, 4));
    final both = YearLog.fromJson(a.merge(b).toJson()).of(2027);
    expect(both.days.length, 5);
    expect(both.longestRun, 4);
    expect(both.prayed, {11, 12});
    final merged = mergeLibraries({'year': a.toJson()}, {'year': b.toJson()});
    expect(YearLog.fromJson(merged['year']).of(2027).chapters.length, 3);
  });

  testWidgets('the app counts what a member does, and the recap shows it', (tester) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    setTestNow(DateTime(2027, 12, 21, 9));
    final state = AppState(repository: MockRepository())..signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com'));
    state.openBible(42, 3);
    state.openBible(44, 8);
    state.openedSong(const Song(id: 47, number: 47, title: 'Yehova naa kaapari', artist: '', image: ''));
    final s = state.yearLog.of(2027);
    expect((s.days.length, s.chapters.length, s.topSong), (1, 2, '47 · Yehova naa kaapari'));

    await tester.pumpWidget(AppScope(state: state, child: MaterialApp(theme: BethelTheme.light(), home: const YearAtBethelScreen(year: 2027))));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await tester.pumpAndSettle();
    expect(find.text('YOUR 2027 AT BETHEL'), findsOneWidget);
    expect(find.text('You spent time with God’s Word on 1 day.'), findsOneWidget);
    await tester.tapAt(const Offset(350, 400));
    await tester.pumpAndSettle();
    expect(find.text('You read 2 chapters.'), findsOneWidget);
    await tester.tapAt(const Offset(350, 400));
    await tester.pumpAndSettle();
    expect(find.text('The song you opened most:\n47 · Yehova naa kaapari'), findsOneWidget);
    // Then prayers and trivia (when there are any), then thank you.
    for (var i = 0; i < 3 && find.text('Share your year').evaluate().isEmpty; i++) {
      await tester.tapAt(const Offset(350, 400));
      await tester.pumpAndSettle();
    }
    expect(find.text('Thank you for being part of Bethel this year.'), findsOneWidget);
    await tester.tap(find.text('Share your year'));
    await tester.pumpAndSettle();
    expect(find.text('MY 2027 AT BETHEL'), findsOneWidget);
    expect(find.text('1 day in the Word'), findsOneWidget);
    expect(find.text('2 chapters read'), findsOneWidget);
  });
}
