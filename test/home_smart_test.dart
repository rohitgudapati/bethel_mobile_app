import 'package:bethelprayerhouse/app/app_state.dart';
import 'package:bethelprayerhouse/app/clock.dart';
import 'package:bethelprayerhouse/data/mock_repository.dart';
import 'package:bethelprayerhouse/data/models.dart';
import 'package:bethelprayerhouse/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Home puts its sections in a different order depending on the day and time.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => setTestNow(null));

  Future<List<String>> homeOrder(WidgetTester tester, DateTime now, {bool member = false}) async {
    setTestNow(now);
    tester.view.physicalSize = const Size(1170, 2532 * 6); // tall, so every section is built
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final errors = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.toString());
    // Guests don't see the leaderboard or last week's winners; members do.
    final state = AppState(repository: MockRepository());
    member ? state.signInAs(const UserProfile(name: 'Sam Lee', email: 'sam@example.com')) : state.continueAsGuest();
    await tester.pumpWidget(BethelApp(state: state));
    await tester.pumpAndSettle();
    // Home's data arrives after a short (fake) delay.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    FlutterError.onError = previous;
    expect(errors, isEmpty, reason: errors.join('\n---\n'));
    final keys = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('home-'));
    final found = keys.evaluate().map((e) => (e.widget.key as ValueKey<String>).value.substring(5)).toList();
    final y = {for (final k in found) k: tester.getTopLeft(find.byKey(ValueKey('home-$k'))).dy};
    found.sort((a, b) => y[a]!.compareTo(y[b]!));
    expect(tester.takeException(), isNull);
    return found;
  }

  testWidgets('Sunday 3:10 PM: the live stream comes first', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 13, 15, 10));
    expect(o.first, 'live');
    expect(o[1], 'verse');
    expect(o, isNot(contains('replay')));
  });

  testWidgets('Sunday 2:40 PM: starting soon above the verse', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 13, 14, 40));
    expect(o.take(2), ['startingSoon', 'verse']);
  });

  testWidgets('Special Meetings, Sunday 3:10 PM: the banner leads Home and is the live card', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 6, 15, 10));
    expect(o.take(2), ['eventBanner', 'verse']);
    expect(o, isNot(contains('live')));
    expect(find.textContaining('LIVE NOW'), findsOneWidget);
    expect(find.text('Watch live'), findsOneWidget);
  });

  testWidgets('Special Meetings, Sunday 2:40 PM: the banner, then starting soon', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 6, 14, 40));
    expect(o.take(3), ['eventBanner', 'startingSoon', 'verse']);
  });

  testWidgets('two weeks before Special Meetings: the banner under the verse', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 11, 24, 10));
    expect(o.first, 'verse');
    expect(o.indexOf('eventBanner'), lessThan(o.indexOf('thisWeek')));
    expect(find.textContaining('IN 11 DAYS'), findsOneWidget);
  });

  testWidgets('before the banner’s show-from date, and after the last day: no banner', (tester) async {
    expect(await homeOrder(tester, DateTime(2026, 11, 18, 10)), isNot(contains('eventBanner')));
  });

  testWidgets('the day after Special Meetings: the banner is gone', (tester) async {
    expect(await homeOrder(tester, DateTime(2026, 12, 9, 8)), isNot(contains('eventBanner')));
  });

  testWidgets('Sunday 7 PM: replay right under the verse', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 13, 19));
    expect(o.take(3), ['verse', 'nextUp', 'replay'], reason: 'the verse leads; the next service sits under it');
    expect(find.text('MISSED IT?'), findsOneWidget);
    expect(find.text('Watch today’s Sunday Worship Service'), findsOneWidget);
    // Saturday's song Premiere says what it is, and is never "Missed it?".
    expect(o.indexOf('newVideo'), o.indexOf('replay') + 1);
    expect(find.text('NEW SONG'), findsOneWidget);
    expect(find.text('Nee Krupa · New Telugu worship song'), findsOneWidget);
  });

  testWidgets('Sunday 7 PM during Special Meetings: the banner leads, the replay under the verse', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 6, 19));
    expect(o.take(3), ['eventBanner', 'verse', 'replay']);
  });

  testWidgets('Monday morning: Sunday’s replay is still up, then last week’s winners', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 14, 8), member: true);
    expect(o.take(3), ['verse', 'nextUp', 'replay']);
    expect(find.text('Watch yesterday’s Sunday Worship Service'), findsOneWidget);
    expect(o.indexOf('lastWeekWinners'), greaterThan(o.indexOf('replay')));
  });

  testWidgets('Monday evening: last week’s winners right under the verse; no weekly board below', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 14, 18), member: true);
    expect(o.take(2), ['verse', 'nextUp']);
    expect(o, contains('lastWeekWinners'));
    expect(o, isNot(contains('replay')), reason: 'more than 24 hours after the service');
    expect(o, isNot(contains('leaderboard')));
  });

  testWidgets('Special Meetings day before 11 AM: the verse first, the banner right under it', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 5, 10));
    expect(o.take(2), ['verse', 'eventBanner']);
  });

  testWidgets('Special Meetings day: the event banner leads Home', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 5, 11));
    expect(o.take(2), ['eventBanner', 'verse']);
    expect(o, isNot(contains('nextUp')));
    expect(find.textContaining('SESSION 1 OF 4'), findsOneWidget);
  });

  testWidgets('ordinary weekday: verse, trivia, then browsing', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 9, 8), member: true);
    expect(o.take(2), ['verse', 'nextUp'], reason: 'Wednesday morning: the verse, then the Sister’s Meeting at noon');
    expect(o.indexOf('trivia'), lessThan(o.indexOf('thisWeek')));
    expect(o.indexOf('comingUp'), lessThan(o.indexOf('playlists')), reason: 'Christmas (sample) is after this week');
    expect(o.indexOf('thisWeek'), lessThan(o.indexOf('playlists')));
    expect(o, contains('leaderboard'));
    expect(o.last, 'planStart', reason: 'no reading plan yet');
  });

  testWidgets('Wednesday 7:15 PM: “Join on Zoom” for Bible study comes first', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 16, 19, 15));
    expect(o.first, 'joinOnline');
    expect(find.text('Tap here to join on Zoom'), findsOneWidget);
  });

  testWidgets('Wednesday 6:45 PM: within the hour, “Bible study tonight” goes above the verse', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 16, 18, 45));
    expect(o.take(2), ['onlineToday', 'verse']);
  });

  testWidgets('Wednesday afternoon: the verse first, “Bible study tonight” right under it', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 16, 14));
    expect(o.take(2), ['verse', 'onlineToday']);
    expect(find.text('TONIGHT · 7:30 PM'), findsOneWidget);
    expect(find.text('Bible Study on Zoom'), findsOneWidget);
    expect(find.text('Bible Study'), findsNothing, reason: 'the top card’s service is not repeated in This week');
  });

  testWidgets('Tuesday: the next service on top, then This week without it, Coming up and the leaderboard list', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 15, 10));
    expect(o.take(2), ['verse', 'nextUp']);
    expect(find.text('TOMORROW · 12:00 PM'), findsOneWidget, reason: 'Sister’s Meeting, Wednesday noon');
    expect(find.text('Today’s 5 questions'), findsOneWidget);
    expect(find.text('Church Prayer Meeting'), findsOneWidget);
    expect(find.text('Christmas Service'), findsOneWidget);
    expect(find.text('Need prayer?'), findsOneWidget);
    expect(o.indexOf('playlists'), lessThan(o.indexOf('needPrayer')));
  });

  // Wednesday Dec 2, 2026: Sister's Meeting at noon (in person), Bible Study at 7:30 PM (Zoom).
  testWidgets('Wednesday morning: the Sister’s Meeting leads, not the evening Bible Study', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 2, 9));
    expect(o.take(2), ['verse', 'nextUp']);
    expect(find.descendant(of: find.byKey(const ValueKey('home-nextUp')), matching: find.textContaining('Sister')), findsWidgets);
  });

  testWidgets('Wednesday 11:30: the Sister’s Meeting is starting soon', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 2, 11, 30));
    expect(o.first, 'startingSoon');
  });

  testWidgets('Wednesday 12:30: once it has started, Bible Study tonight takes the top card', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 2, 12, 30));
    expect(o.take(2), ['verse', 'onlineToday']);
    expect(find.descendant(of: find.byKey(const ValueKey('home-onlineToday')), matching: find.textContaining('Bible Study')), findsWidgets);
  });

  testWidgets('Wednesday 7:15 PM: join Bible Study', (tester) async {
    final o = await homeOrder(tester, DateTime(2026, 12, 2, 19, 15));
    expect(o.first, 'joinOnline');
  });
}
